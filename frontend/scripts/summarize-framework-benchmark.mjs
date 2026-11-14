import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const output = path.join(root, 'test-results/framework-benchmark');
const captured = JSON.parse(await readFile(path.join(output, 'builds.json'), 'utf8'));
const comparison = JSON.parse(await readFile(path.join(output, 'comparison.json'), 'utf8'));
const live = JSON.parse(await readFile(path.join(output, 'live-react.json'), 'utf8'));
const stats = values => {
  const sorted = values.filter(value => value !== null && Number.isFinite(value)).sort((a, b) => a - b);
  const middle = sorted.length / 2;
  return { median: sorted.length % 2 ? sorted[Math.floor(middle)] : (sorted[middle - 1] + sorted[middle]) / 2, min: sorted[0], max: sorted.at(-1), n: sorted.length };
};
const sum = (items, key) => items.reduce((total, item) => total + (item[key] || 0), 0);
function resourceSummary(sample) {
  const js = resource => /\.js$/.test(new URL(resource.name).pathname);
  const css = resource => /\.css$/.test(new URL(resource.name).pathname);
  const unique = [...new Map(sample.resources.map(resource => [resource.name, resource])).values()];
  const transferred = sample.resources.filter(resource => resource.transferSize > 0);
  return {
    jsDecodedBytes: sum(unique.filter(js), 'decodedBodySize'),
    cssDecodedBytes: sum(unique.filter(css), 'decodedBodySize'),
    jsDownloadedBodyBytes: sum(transferred.filter(js), 'encodedBodySize'),
    cssDownloadedBodyBytes: sum(transferred.filter(css), 'encodedBodySize'),
    codeDownloadedBodyBytes: sum(transferred.filter(resource => js(resource) || css(resource)), 'encodedBodySize'),
    totalDownloadedBodyBytes: sum(transferred, 'encodedBodySize') + (sample.navigation.transferSize ? sample.navigation.encodedBodySize : 0),
    resourceTimingTransferBytes: sum(sample.resources, 'transferSize') + sample.navigation.transferSize,
    jsNetworkRequests: transferred.filter(js).length,
    cssNetworkRequests: transferred.filter(css).length,
    networkRequests: transferred.length + 1,
  };
}
function summarize(run) {
  const groups = [];
  for (const label of [...new Set(run.samples.map(sample => sample.label))]) {
    for (const profile of [...new Set(run.samples.map(sample => sample.profile))]) {
      for (const cacheState of ['cold', 'warm']) {
        const samples = run.samples.filter(sample => sample.label === label && sample.profile === profile && sample.cacheState === cacheState);
        if (!samples.length) continue;
        const resources = samples.map(resourceSummary);
        groups.push({
          label, profile, cacheState,
          fcpMs: stats(samples.map(sample => sample.fcp)),
          lcpMs: stats(samples.map(sample => sample.lcp?.startTime ?? null)),
          domLayoutReadyMs: stats(samples.map(sample => sample.readyAt)),
          firstSixCardImagesLoadedMs: stats(samples.map(sample => sample.firstCardsImagesReadyAt)),
          observedExcessLongTaskMs: stats(samples.map(sample => sample.blockingMs)),
          resources: Object.fromEntries(Object.keys(resources[0]).map(key => [key, stats(resources.map(resource => resource[key]))])),
          cards: [...new Set(samples.map(sample => sample.cards))],
          pageErrors: samples.flatMap(sample => sample.pageErrors),
          failedRequests: samples.flatMap(sample => sample.failedRequests),
        });
      }
    }
  }
  return groups;
}
const inventories = captured.builds.map(build => {
  const code = build.files.filter(file => /\.(js|css)$/.test(file.path));
  const proof = build.files.filter(file => file.path.startsWith('proof/'));
  return {
    label: build.label, deployment: build.id, totalFiles: build.files.length, totalBytes: build.totalBytes,
    proofBytes: sum(proof, 'bytes'), excludingProofBytes: build.totalBytes - sum(proof, 'bytes'),
    allJsBytes: sum(code.filter(file => file.path.endsWith('.js')), 'bytes'),
    allCssBytes: sum(code.filter(file => file.path.endsWith('.css')), 'bytes'),
    allJsCssBytes: sum(code, 'bytes'), allJsCssGzip9Bytes: sum(code, 'gzip9Bytes'), allJsCssBrotli5Bytes: sum(code, 'brotli5Bytes'),
    fontBytes: sum(build.files.filter(file => /\.(woff2?|ttf)$/.test(file.path)), 'bytes'),
  };
});
const firstCards = Object.fromEntries(['svelte', 'react-current'].map(label => [label,
  comparison.samples.find(sample => sample.label === label).firstCards.map(text => text.replace(/\s/g, '')),
]));
const sameCards = JSON.stringify(firstCards.svelte) === JSON.stringify(firstCards['react-current']);
if (!sameCards) throw Error('First six fixture cards differ; investigate before comparing.');
const result = {
  checkedAt: new Date().toISOString(), browser: comparison.browser, inventories,
  comparison: summarize(comparison), liveReact: summarize(live),
  equivalence: { sameFirstSixCards: sameCards, firstCards, cardsPerApp: 89, networkProtocol: [...new Set(comparison.samples.flatMap(sample => sample.resources.map(resource => resource.nextHopProtocol).filter(Boolean)))] },
  caveats: [
    'These are deployed implementations with different feature/dependency dates, not an isolated framework benchmark.',
    'Old deployment hostname requires Vercel login. Comparative timings use SHA-1 verified deployed artifacts on equivalent local HTTPS/HTTP2 servers; live React measurements are a separate sanity check.',
    'Seven samples per app/profile/cache state, medians and ranges; simulated 4x desktop CPU/4G viewport, not real-device field data.',
    'Warm means navigation with warmed asset caches and the same app state, using a different benign query value.',
    'Total artifact includes proof media and unused assets; initial downloads are the meaningful user cost. Download body bytes exclude headers and cached duplicate resources.',
    'FCP/LCP are observed lab paint metrics. Card-image completion is asset loading, not decode or formal time-to-interactive. Observed long-task time is not standard TBT.',
  ],
};
await writeFile(path.join(output, 'summary.json'), JSON.stringify(result, null, 2) + '\n');
console.log(JSON.stringify(result, null, 2));
