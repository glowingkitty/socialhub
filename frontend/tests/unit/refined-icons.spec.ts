import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";
import { LUCIDE } from "../../src/lib/design/generated/lucide";
import { interestIcon } from "../../src/lib/interest-icons";
import { catalog } from "../../src/lib/interests";
import { ACTION_ICONS, GLYPH_ICONS, SECTION_ICONS } from "../../src/lib/refined-icons";

test("the app's Lucide icons are the boards' frozen ones", () => {
  execFileSync("node", ["src/design-system/icons.mjs", "../docs/ui/refined/icons/lucide", "src/lib/design/generated/lucide.ts", "--check"]);
});

test("every refined icon exists", () => {
  for (const name of [...Object.values(GLYPH_ICONS), ...Object.values(ACTION_ICONS), ...Object.values(SECTION_ICONS), ...catalog.interests.map(({ id }) => interestIcon(id))])
    expect(LUCIDE[name], name).toBeTruthy();
  expect(interestIcon("custom:sourdough")).toBe("tag");
});
