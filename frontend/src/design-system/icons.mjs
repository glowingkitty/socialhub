// Turns the refined design's frozen Lucide drawings, and the few drawn for this app (`own` beside
// them), into one typed module for the web app.
//   node frontend/src/design-system/icons.mjs docs/ui/refined/icons/lucide frontend/src/lib/design/generated/lucide.ts [--check]
import { readFile, readdir, writeFile } from "node:fs/promises";
import { join } from "node:path";

const [source, target] = process.argv.slice(2).filter((arg) => arg !== "--check");
const icons = [];
const own = join(source, "../own");
const files = (await Promise.all([source, own].map(async (folder) =>
  (await readdir(folder)).filter((name) => name.endsWith(".svg")).map((file) => ({ folder, file }))))).flat()
  .sort((a, b) => (a.file < b.file ? -1 : 1));
for (const { folder, file } of files) {
  const svg = await readFile(join(folder, file), "utf8");
  const body = svg.slice(svg.indexOf(">", svg.indexOf("<svg")) + 1, svg.lastIndexOf("</svg>"));
  const shapes = [...body.matchAll(/<(\w+)([^>]*?)\/>/g)].map(([, tag, attributes]) =>
    [tag, Object.fromEntries([...attributes.matchAll(/([\w-]+)="([^"]*)"/g)].map(([, name, value]) => [name, value]))]);
  if (!shapes.length || body.replace(/<\w+[^>]*?\/>/g, "").trim()) throw new Error(`Unexpected drawing: ${file}`);
  icons.push(`  ${JSON.stringify(file.replace(".svg", ""))}: ${JSON.stringify(shapes)},`);
}
const text = `// Generated from docs/ui/refined/icons/lucide (Lucide 1.96.0, ISC; see THIRD_PARTY_NOTICES.md) and icons/own. Run design-system/icons.mjs to update.
export type LucideShape = readonly [tag: string, attributes: Readonly<Record<string, string>>];
const icons = {
${icons.join("\n")}
} satisfies Record<string, readonly (readonly [string, Record<string, string>])[]>;
export type LucideName = keyof typeof icons;
export const LUCIDE = icons as unknown as Record<LucideName, readonly LucideShape[]>;
`;
if (process.argv.includes("--check")) {
  if (await readFile(target, "utf8").catch(() => "") !== text) throw new Error(`Stale generated file: ${target}`);
} else await writeFile(target, text);
