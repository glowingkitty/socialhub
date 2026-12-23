#!/usr/bin/env node
// Markdown summary for the web-core suite (scripts/e2b.sh web-core): WASM size (from
// scripts/build-web-core.sh output) and the core's load time per browser engine (the
// `core-timings` attachments of tests/real/account-contacts.spec.ts in the JSON report).
//   node frontend/scripts/web-core-summary.mjs wasm-size.txt frontend/test-results/real-results.json
import { existsSync, readFileSync } from 'node:fs';

const [sizeFile, reportFile] = process.argv.slice(2);
const out = ['## WASM client core', ''];
if (sizeFile && existsSync(sizeFile)) {
  const lines = readFileSync(sizeFile, 'utf8').split('\n').filter((l) => /MiB/.test(l));
  out.push(...lines.map((l) => `- ${l.trim()}`), '');
}
const rows = [];
let passed = 0, failed = 0;
function walk(suite) {
  for (const s of suite.suites ?? []) walk(s);
  for (const spec of suite.specs ?? [])
    for (const t of spec.tests ?? [])
      for (const r of t.results ?? []) {
        if (r.status === 'passed') passed++;
        else if (r.status !== 'skipped') failed++;
        for (const a of r.attachments ?? [])
          if (a.name === 'core-timings' && a.body) rows.push(JSON.parse(Buffer.from(a.body, 'base64').toString('utf8')));
      }
}
if (reportFile && existsSync(reportFile)) walk(JSON.parse(readFileSync(reportFile, 'utf8')));
out.push(`Real-backend e2e: ${passed} passed, ${failed} failed.`, '');
if (rows.length) {
  out.push('| Engine | Load | WASM fetch + compile | Journal restore |', '|---|---|---|---|');
  for (const { project, timings } of rows)
    timings.forEach((t, i) => out.push(`| ${project} | ${i === 0 ? 'first (cold)' : `reload ${i}`} | ${t.wasm_ms} ms | ${t.restore_ms} ms |`));
}
console.log(out.join('\n'));
