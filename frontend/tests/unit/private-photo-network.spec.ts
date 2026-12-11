import { expect, test } from "@playwright/test";
import { photoModelFetch } from "../../src/lib/private-photo/network";

const origin = "https://socialhub.example";
const endpoint = "https://events.desertant.com/api/v1";
const apiKey = "dal_test";
const installId = "8dfe554b-7b6b-4b6b-96c8-87d7f0c235c9";
const token = "vendor-issued-license";
const grant = {
  model: "face", modelVersion: "v1.0.0", key: apiKey, installId, platform: "web",
  app: { id: "socialhub.example" }, sdk: { name: "desert-ant-core", version: "6.0.1" },
};

test("the photo worker can fetch pinned assets and licence metadata only", async () => {
  const sent: Request[] = [];
  const guardedFetch = photoModelFetch(async (input, init) => {
    sent.push(new Request(input, init));
    return new Response("ok");
  }, {
    origin, appId: "socialhub.example", apiKey, installId: () => installId, token: () => token,
  });
  const post = (url: string, value: unknown) => guardedFetch(url, {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(value),
  });
  const face = `${origin}/models/private-photo/face_detect.tflite`;
  const license = `${endpoint}/license`;
  const activate = `${endpoint}/activate`;
  await guardedFetch(face, { headers: { "X-Photo": "private-pixels" } });
  await post(license, grant);
  await post(activate, { model: "moderator", modelVersion: "v1.1.0", key: apiKey, license: token });

  const photoCanary = "private-photo-or-message-canary";
  await expect(post(license, { ...grant, jpeg: photoCanary })).rejects.toThrow("denied");
  await expect(post(license, { ...grant, installId: photoCanary })).rejects.toThrow("denied");
  await expect(post(license, { ...grant, app: { id: photoCanary } })).rejects.toThrow("denied");
  await expect(post(activate, { model: "face", modelVersion: "v1.0.0", key: apiKey, license: photoCanary })).rejects.toThrow("denied");
  await expect(post(face, photoCanary)).rejects.toThrow("denied");
  await expect(post(`${endpoint}/upload`, photoCanary)).rejects.toThrow("denied");
  await expect(guardedFetch(`${face}?data=${photoCanary}`)).rejects.toThrow("denied");
  await expect(guardedFetch(`https://third-party.example/${photoCanary}`)).rejects.toThrow("denied");
  expect(sent.map(request => request.url)).toEqual([face, license, activate]);
  expect(sent[0].headers.has("X-Photo")).toBe(false);
  expect(sent.every(request => request.credentials === "omit" && request.redirect === "error")).toBe(true);
  expect(await sent[1].json()).toEqual(grant);
  expect(JSON.stringify(await sent[2].json())).not.toContain(photoCanary);
});
