import { expect, test } from "@playwright/test";
import { plusStep } from "../../src/lib/plus-signup";

test("whoever has Plus is done, never sent to pay", () => {
  for (const back of [null, { checkout: "success" }, { checkout: "cancel" }]) expect(plusStep({ plan: "plus" }, back)).toBe("done");
});

test("a new account pays once; a paid one that isn't confirmed yet is never sent to pay again", () => {
  expect(plusStep({ plan: "free" }, null)).toBe("pay");
  // The browser's Back from the payment page brings no answer with it.
  expect(plusStep({ plan: "free" }, null, true)).toBe("stopped");
  expect(plusStep({ plan: "free" }, { checkout: "cancel" })).toBe("stopped");
  expect(plusStep({ plan: "free" }, { checkout: "success" })).toBe("unconfirmed");
});
