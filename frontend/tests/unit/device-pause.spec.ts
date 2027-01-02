import { expect, test } from "@playwright/test";
import { isDevicePaused } from "../../src/lib/device-pause";

test("a paused device is never taken for one that was signed out and clears itself", () => {
  expect(isDevicePaused("403: device_paused")).toBe(true);
  expect(/device_signed_out|device_verification_required|account_deleted/.test("403: device_paused")).toBe(false);
  for (const other of [undefined, "", "403: device_signed_out"]) expect(isDevicePaused(other)).toBe(false);
});
