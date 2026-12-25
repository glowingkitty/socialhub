import { readFileSync } from "node:fs";
import { expect, test } from "@playwright/test";

const read = (path: string) => readFileSync(new URL(`../../${path}`, import.meta.url), "utf8");
const { refined, palettes } = JSON.parse(read("src/lib/design/tokens.json"));
const boards = read("../docs/ui/refined/gen.py");

/** The boards' own names for the app's colour roles. */
const ROLES = { bg: "page", sf: "surface", st: "surface-strong", ink: "ink", mu: "muted", ln: "line", ac: "accent", as_: "accent-soft",
  on: "inverse", map: "map", road: "road", shade: "shade", ok: "success" };

function board(name: string): Record<string, string> {
  const body = boards.match(new RegExp(`^${name}=dict\\((.*)\\)$`, "m"))![1];
  return Object.fromEntries([...body.matchAll(/(\w+)='([^']*)'/g)].map(([, key, value]) => [key, value]));
}
function hex(value: string) {
  const parts = value.match(/^rgba\((\d+),(\d+),(\d+),([\d.]+)\)$/);
  if (!parts) return value;
  return `#${[...parts.slice(1, 4).map(Number), Math.round(Number(parts[4]) * 255)].map((part) => part.toString(16).padStart(2, "0")).join("")}`;
}

for (const [dictionary, mode] of [["D", "dark"], ["Li", "light"]] as const) {
  test(`the refined ${mode} colours are the boards' colours`, () => {
    const colors = refined.palettes.terracotta[mode];
    for (const [key, role] of Object.entries(ROLES)) expect(colors[role], role).toBe(hex(board(dictionary)[key]));
  });
}

test("the refined design keeps the three palettes and leaves today's values alone", () => {
  expect(Object.keys(refined.palettes)).toEqual(palettes.map(({ id }: { id: string }) => id));
  const css = read("src/lib/design/generated/tokens.css");
  const start = css.indexOf('[data-design="refined"]');
  expect(start).toBeGreaterThan(0);
  const selectors = css.slice(css.lastIndexOf("}", start) + 1).match(/^\S.*(?= \{$)/gm)!;
  for (const selector of selectors.flatMap((group) => group.split(", "))) expect(selector).toContain('[data-design="refined"]');
});
