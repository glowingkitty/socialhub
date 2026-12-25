import { expect, test } from "@playwright/test";
import { chooseDesign, REFINED } from "../../src/lib/refined";

function memory() {
  const values = new Map<string, string>();
  return { getItem: (key: string) => values.get(key) ?? null, setItem: (key: string, value: string) => void values.set(key, value) };
}

test("the refined design is the default, and a link's choice stays in this browser", () => {
  const storage = memory();
  expect(REFINED).toBe(false); // no window here
  expect(chooseDesign("", storage)).toBe("refined");
  expect(chooseDesign("?design=current", storage)).toBe("current");
  expect(chooseDesign("?theme=dark", storage)).toBe("current");
  expect(chooseDesign("?design=refined", storage)).toBe("refined");
  expect(chooseDesign("", storage)).toBe("refined");
});

test("a build can set the default, and a remembered choice still wins", () => {
  const storage = memory();
  expect(chooseDesign("", storage, "current")).toBe("current");
  chooseDesign("?design=refined", storage, "current");
  expect(chooseDesign("", storage, "current")).toBe("refined");
});

test("an unknown value changes nothing and blocked storage still follows the link", () => {
  const storage = memory();
  chooseDesign("?design=current", storage);
  expect(chooseDesign("?design=other", storage)).toBe("current");
  const blocked = { getItem() { throw new Error("blocked"); }, setItem() { throw new Error("blocked"); } };
  expect(chooseDesign("?design=current", blocked)).toBe("current");
  expect(chooseDesign("", blocked)).toBe("refined");
});
