import { expect, test } from "@playwright/test";
import { chooseHome } from "../../src/lib/home/switch";

const storage = () => { const kept = new Map<string, string>(); return { getItem: (key: string) => kept.get(key) ?? null, setItem: (key: string, value: string) => void kept.set(key, value) }; };

test("Home is off unless the link or this browser says so", () => {
  const kept = storage();
  expect(chooseHome("", kept, false)).toBe(false);
  expect(chooseHome("?home=on", kept, false)).toBe(true);
  expect(chooseHome("", kept, false)).toBe(true);
  expect(chooseHome("?home=off", kept, true)).toBe(false);
  expect(chooseHome("", undefined, true)).toBe(true);
});
