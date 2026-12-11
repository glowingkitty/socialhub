import { expect, test, type Page } from "@playwright/test";
import { renameSync, symlinkSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { account, opened, signedIn, signUp } from "./backend";
import { proofCaptions } from "./proof";

const webDir = fileURLToPath(new URL("../../", import.meta.url));
const version = (page: Page) => page.locator('meta[name="socialhub-build"]').getAttribute("content");

function promote(build: "build-real" | "build-next") {
  symlinkSync(build, webDir + "build-live.next");
  renameSync(webDir + "build-live.next", webDir + "build-live");
}

test.skip(process.env.SOCIALHUB_PWA_TEST !== "1", "Run with E2B web-core --project=pwa.");

test("regular signup works in the installable app", async ({ page }, info) => {
  const user = account("pwa");
  const captions = proofCaptions(info);
  await signUp(page, user);
  await page.screenshot({ path: info.outputPath("signed-in.png") });
  captions.endStep("A new user signs up through the usual email flow.");
  await page.reload();
  await signedIn(page, user);
  captions.endStep("The signed-in session survives an online reload.");
  await captions.save();
});

test("install control, Web Push worker and network-only navigation survive upgrade and rollback", async ({ page, context, request }, info) => {
  const captions = proofCaptions(info);
  const assertHeader = async (path: string, value: string) => {
    const response = await request.get(path);
    expect(response.ok(), path).toBe(true);
    expect(response.headers()["cache-control"], path).toBe(value);
    return response;
  };
  for (const path of ["/", "/index.html", "/legal/privacy", "/connect"]) {
    const navigation = await assertHeader(path, "no-store");
    expect(navigation.headers()["content-type"]).toContain("text/html");
  }
  await assertHeader("/reminder-sw.js", "no-store");
  await assertHeader("/notification-seal.js", "no-store");
  const manifestResponse = await assertHeader("/pwa/manifest.webmanifest", "no-store");
  const manifest = await manifestResponse.json();
  expect(manifest).toMatchObject({ id: "/", start_url: "/", scope: "/", display: "standalone" });
  for (const icon of manifest.icons) {
    const response = await assertHeader(icon.src, "no-store");
    const png = await response.body();
    expect(`${png.readUInt32BE(16)}x${png.readUInt32BE(20)}`).toBe(icon.sizes);
  }

  await page.goto("/#people");
  await opened(page);
  const buildA = await version(page);
  expect(buildA).toMatch(/^[a-f0-9]{64}$/);
  expect(await (await assertHeader("/pwa/version.json", "no-store")).json()).toEqual({ version: buildA });
  const script = await page.locator('script[type="module"][src]').first().getAttribute("src");
  expect(script).toMatch(/^\/assets\//);
  await assertHeader(script!, "public, max-age=31536000, immutable");
  expect((await request.get("/assets/missing-aBc123de.js")).status()).toBe(404);

  await expect(page.locator('link[rel="manifest"]')).toHaveAttribute("href", "/pwa/manifest.webmanifest");
  const cdp = await context.newCDPSession(page);
  const appManifest = await cdp.send("Page.getAppManifest");
  expect(appManifest.errors.filter((error) => error.critical)).toEqual([]);
  await page.evaluate(() => {
    const event = new Event("beforeinstallprompt", { cancelable: true });
    Object.assign(event, { prompt: async () => { document.documentElement.dataset.installPrompt = "called"; } });
    window.dispatchEvent(event);
  });
  const install = page.getByRole("region", { name: "Install SocialHub" });
  await expect(install).toBeVisible();
  const header = await page.locator(".app-header").boundingBox();
  const notice = await install.boundingBox();
  expect(notice!.y).toBeGreaterThanOrEqual(header!.y + header!.height);
  await page.screenshot({ path: info.outputPath("install.png") });
  await install.getByRole("button", { name: "Install" }).click();
  await expect(page.locator("html")).toHaveAttribute("data-install-prompt", "called");
  await expect(install).toHaveCount(0);
  captions.endStep("The Install control invokes Chrome’s install event when available.");

  await context.grantPermissions(["notifications"]);
  const registration = new Promise<string>((resolve) => {
    cdp.on("ServiceWorker.workerRegistrationUpdated", ({ registrations }) => {
      const current = registrations.find(({ isDeleted, scopeURL }) => !isDeleted && scopeURL === "http://localhost:5188/");
      if (current) resolve(current.registrationId);
    });
  });
  await cdp.send("ServiceWorker.enable");
  await expect.poll(() => page.evaluate(() => navigator.serviceWorker.controller?.scriptURL)).toMatch(/\/reminder-sw\.js$/);
  await cdp.send("ServiceWorker.deliverPushMessage", {
    origin: "http://localhost:5188", registrationId: await registration, data: '{"test":true}',
  });
  await expect.poll(() => page.evaluate(async () => {
    const reg = await navigator.serviceWorker.ready;
    return (await reg.getNotifications({ tag: "socialhub-test" })).map((notification) => notification.title);
  })).toEqual(["Test notification"]);
  captions.endStep("The installed worker displays a notification from a simulated browser push event.");

  try {
    promote("build-next");
    const { version: buildB } = await (await assertHeader("/pwa/version.json", "no-store")).json();
    expect(buildB).not.toBe(buildA);
    await page.evaluate(() => window.dispatchEvent(new Event("online")));
    const update = page.getByRole("region", { name: "SocialHub update" });
    await expect(update).toBeVisible();
    await page.screenshot({ path: info.outputPath("reload-offer.png") });
    expect(await version(page)).toBe(buildA);
    captions.endStep("The running app offers a reload and keeps its current page open.");

    const cold = await context.newPage();
    try {
      const response = await cold.goto("/#people");
      expect(response?.fromServiceWorker()).toBe(false);
      expect(await version(cold)).toBe(buildB);
    } finally {
      await cold.close();
    }

    await update.getByRole("button", { name: "Later" }).click();
    await expect(update).toHaveCount(0);
    expect(await version(page)).toBe(buildA);
    await page.reload();
    expect(await version(page)).toBe(buildB);
    await expect(update).toHaveCount(0);
    captions.endStep("A new launch and an ordinary reload both open the new release.");

    promote("build-real");
    await page.evaluate(() => window.dispatchEvent(new Event("pageshow")));
    await expect(update).toBeVisible();
    await update.getByRole("button", { name: "Reload" }).click();
    await expect.poll(() => version(page)).toBe(buildA);
    await expect(update).toHaveCount(0);
    const cachedDocuments = await page.evaluate(async () => {
      const documents: string[] = [];
      for (const name of await caches.keys()) {
        const cache = await caches.open(name);
        for (const request of await cache.keys()) {
          const response = await cache.match(request);
          if (request.mode === "navigate" || response?.headers.get("content-type")?.includes("text/html")) {
            documents.push(request.url);
          }
        }
      }
      return documents;
    });
    expect(cachedDocuments).toEqual([]);
    captions.endStep("Rolling back uses the same prompt and reload path. The worker stores no HTML.");
  } finally {
    promote("build-real");
    await captions.save();
  }
});
