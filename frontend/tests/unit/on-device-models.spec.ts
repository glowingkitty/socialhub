import { createHash } from "node:crypto";
import { expect, test } from "@playwright/test";
import { automaticModelLimit, verifySmallModelAsset } from "../../src/lib/on-device-models";

test("the automatic download limit includes exactly 30 decimal MB", async () => {
  const bytes = new Uint8Array(30_000_000);
  const digest = createHash("sha256").update(bytes).digest("hex");
  expect(automaticModelLimit).toBe(bytes.byteLength);
  const verified = await verifySmallModelAsset(digest, new Response(bytes));
  expect(verified.headers.get("content-length")).toBe("30000000");
  await expect(verifySmallModelAsset(digest, new Response(new Uint8Array(30_000_001))))
    .rejects.toThrow("model_requires_consent");
});

test("downloads must match the pinned model revision", async () => {
  const digest = createHash("sha256").update("new revision").digest("hex");
  await expect(verifySmallModelAsset(digest, new Response("old revision"))).rejects.toThrow("model_integrity_failed");
  const verified = await verifySmallModelAsset(digest, new Response("new revision"));
  expect(await verified.text()).toBe("new revision");
});
