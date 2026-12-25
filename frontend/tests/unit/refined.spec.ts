import { expect, test } from "@playwright/test";
import { chooseDesign, REFINED } from "../../src/lib/refined";

function memory() {
  const values = new Map<string, string>();
  return { getItem: (key: string) => values.get(key) ?? null, setItem: (key: string, value: string) => void values.set(key, value),
    removeItem: (key: string) => void values.delete(key) };
}

test("the refined design is off until a link turns it on, and then stays on in this browser", () => {
  const storage = memory();
  expect(REFINED).toBe(false);
  expect(chooseDesign("", storage)).toBe("current");
  expect(chooseDesign("?design=refined", storage)).toBe("refined");
  expect(chooseDesign("?theme=dark", storage)).toBe("refined");
  expect(chooseDesign("?design=current", storage)).toBe("current");
  expect(chooseDesign("", storage)).toBe("current");
});

test("an unknown value changes nothing and blocked storage still follows the link", () => {
  const storage = memory();
  chooseDesign("?design=refined", storage);
  expect(chooseDesign("?design=other", storage)).toBe("refined");
  const blocked = { getItem() { throw new Error("blocked"); }, setItem() { throw new Error("blocked"); }, removeItem() { throw new Error("blocked"); } };
  expect(chooseDesign("?design=refined", blocked)).toBe("refined");
  expect(chooseDesign("", blocked)).toBe("current");
});
