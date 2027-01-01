import { expect, test } from "@playwright/test";
import QRCode from "qrcode";
import { INSTAGRAM_QR, mockPlaces } from "../contact-helpers";
import { healthy } from "../helpers";
import { openRefined } from "../refined";

// "Share my profile" in the refined design (docs/ui/refined: R2Connect, PhScan, PhAddNo and their iPad and laptop boards).
const share = "/?design=refined&panel=share#people";
const png = async (text: string) => ({ name: "code.png", mimeType: "image/png", buffer: await QRCode.toBuffer(text, { width: 500 }) });

test("my code, the name, the meeting place and the two buttons, nothing without a function", async ({ page }) => {
  await openRefined(page, "ShareProfile", "meeting");
  const look = page.getByRole("region", { name: "Share profile" });
  const code = look.getByRole("img", { name: /QR code/ });
  await expect(code).toBeVisible();
  await expect(look.getByRole("button", { name: "My code" })).toHaveAttribute("aria-pressed", "true");
  await expect(look.getByTestId("share-meeting")).toContainText("You’re meeting herexHain Hack & Makespace");
  // The people waiting stay reachable; no eye, no light.
  expect(await look.getByRole("button").evaluateAll((buttons) => buttons.map((button) => button.getAttribute("aria-label") ?? button.textContent))).toEqual(
    ["Close share profile", "My code", "Scan", "You’re meeting herexHain Hack & Makespace", "Add someone without scanning", "Share link", expect.stringMatching(/^\d+ (person says|people say) you’ve met$/)]);
  const wide = page.viewportSize()!.width >= 900;
  const box = (await look.locator(".share-code").boundingBox())!;
  expect(Math.round(box.width)).toBe(wide ? 416 : 342);
  expect(Math.round(box.x + box.width / 2)).toBe(page.viewportSize()!.width / 2);
  const button = (await look.getByRole("button", { name: "Share link" }).boundingBox())!;
  expect(Math.round(button.height)).toBe(60);
  expect(button.y + button.height).toBeLessThan(page.viewportSize()!.height);
  await healthy(page);
});

test("without a known meeting place the card offers to add one", async ({ page }) => {
  await openRefined(page, "ShareProfile", "alone");
  await expect(page.getByRole("button", { name: "Share link" })).toBeVisible();
  await expect(page.getByTestId("share-meeting")).toHaveText("Add where you’re meeting");
  await expect(page.getByText("You’re meeting here")).toHaveCount(0);
});

test("the card changes where you are meeting, keeps it after a reload and takes it away", async ({ page }) => {
  await mockPlaces(page);
  await page.goto(share);
  const card = page.getByTestId("share-meeting");
  await card.click();
  const sheet = page.locator(".met-sheet");
  await expect(sheet).toContainText("For people who scan your code today");
  // Now, so without a date.
  await expect(sheet.locator(".met-sheet-when")).toHaveCount(0);
  await sheet.getByRole("button", { name: "Search a place or event" }).click();
  await page.locator(".place-chooser input[type=search]").fill("Drawing Room");
  await page.locator(".place-chooser [data-section=places] .place-chooser-row").first().click();
  await sheet.getByRole("button", { name: "Save" }).click();
  await expect(card).toHaveText("You’re meeting hereDrawing Room Café");
  await page.evaluate(() => (window as unknown as { __shFlush: () => Promise<void> }).__shFlush());
  await page.reload();
  await expect(card).toHaveText("You’re meeting hereDrawing Room Café");
  await card.click();
  const names = await sheet.locator(".met-sheet-tiles button").allInnerTexts();
  expect(new Set(names).size).toBe(names.length);
  await sheet.getByRole("button", { name: "Remove place" }).click();
  await expect(card).toHaveText("Add where you’re meeting");
  await healthy(page);
});

for (const [width, height] of [[320, 568], [390, 664], [768, 1024], [1024, 700], [1440, 900]])
  test(`everything fits without scrolling at ${width}×${height}`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    await openRefined(page, "ShareProfile", "meeting");
    await expect(page.locator(".share-code img")).toBeVisible();
    const [close, group] = [await page.locator(".share-close").boundingBox(), await page.locator(".share-switch").boundingBox()];
    expect(close!.x + close!.width).toBeLessThanOrEqual(group!.x);
    expect(group!.x + group!.width).toBeLessThanOrEqual(width);
    // With the meeting place and the people waiting, the most the page can hold.
    for (const part of [page.getByTestId("share-meeting"), page.getByRole("button", { name: "Share link" }), page.locator(".share-pending")]) await expect(part).toBeInViewport({ ratio: 1 });
    expect(await page.locator(".share-look").evaluate((node) => node.scrollHeight - node.clientHeight)).toBeLessThanOrEqual(0);
    await healthy(page);
  });

for (const [width, height] of [[667, 375], [844, 390], [932, 430]])
  test(`a phone on its side shows the code beside the name and buttons at ${width}×${height}`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    await openRefined(page, "ShareProfile", "meeting");
    const code = (await page.locator(".share-code").boundingBox())!, name = (await page.getByRole("heading", { name: "Alex" }).boundingBox())!;
    expect(name.x).toBeGreaterThan(code.x + code.width);
    for (const part of [page.locator(".share-code"), page.getByRole("button", { name: "Share link" }), page.locator(".share-pending")]) await expect(part).toBeInViewport({ ratio: 1 });
    await healthy(page);
  });

test("at watch width the code fills the page and every control is reachable", async ({ page }) => {
  await page.setViewportSize({ width: 162, height: 613 });
  await openRefined(page, "ShareProfile", "meeting");
  const code = (await page.locator(".share-code").boundingBox())!;
  expect([Math.round(code.x), Math.round(code.width)]).toEqual([16, 130]);
  for (const button of await page.getByRole("region", { name: "Share profile" }).getByRole("button").all()) {
    await button.scrollIntoViewIfNeeded();
    await expect(button).toBeInViewport({ ratio: 1 });
  }
  await healthy(page);
});

test("a refused camera says so, can be asked again, and a photo still works", async ({ page }) => {
  await mockPlaces(page);
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      (window as unknown as { asked: number }).asked = ((window as unknown as { asked?: number }).asked ?? 0) + 1;
      throw new DOMException("no", "NotAllowedError");
    };
  });
  await page.goto(share);
  expect(await page.evaluate(() => (window as unknown as { asked?: number }).asked)).toBeUndefined();
  await page.getByRole("button", { name: "Scan", exact: true }).click();
  await expect(page.getByText("Camera access was denied. Allow it in your browser settings, or use a photo of the code.")).toBeVisible();
  await page.getByRole("button", { name: "Try camera again" }).click();
  await expect.poll(() => page.evaluate(() => (window as unknown as { asked: number }).asked)).toBe(2);

  const photo = page.getByTestId("scan-photo");
  const chooser = page.waitForEvent("filechooser");
  await page.getByRole("button", { name: "From a photo" }).click();
  await (await chooser).setFiles({ name: "empty.png", mimeType: "image/png", buffer: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=", "base64") });
  await expect(page.getByText("No code found that SocialHub can open. Try another photo.")).toBeVisible();
  await photo.setInputFiles(await png(INSTAGRAM_QR));
  await expect(page.getByRole("region", { name: "Enter a contact" }).getByRole("button", { name: /Instagram linked:/ })).toBeVisible({ timeout: 15000 });
});

test("add someone: a username, another app, by hand and importing go on in the add-contact page", async ({ page }) => {
  await mockPlaces(page);
  const form = page.getByRole("region", { name: "Enter a contact" });
  const open = async () => {
    await page.goto("about:blank");
    await page.goto(share);
    await page.getByRole("button", { name: "Add someone without scanning" }).click();
    return page.getByRole("dialog", { name: "Add someone" });
  };
  let sheet = await open();
  await sheet.getByRole("textbox").fill("@noah");
  await sheet.getByRole("button", { name: "Add", exact: true }).click();
  await expect(form.getByLabel("Name", { exact: true })).toHaveValue(/Noah/);

  sheet = await open();
  await sheet.getByRole("textbox").fill("robin.sketches.demo");
  await sheet.getByRole("button", { name: "Add", exact: true }).click();
  await expect(sheet.getByRole("alert")).toHaveText("Choose the app this username or number belongs to.");
  await sheet.getByRole("button", { name: "Instagram" }).click();
  await expect(form.getByRole("button", { name: /Instagram linked:/ })).toBeVisible();

  sheet = await open();
  await sheet.getByRole("button", { name: "By hand" }).click();
  await expect(form.getByLabel("Name", { exact: true })).toBeFocused();
  await expect(form.getByLabel("Name", { exact: true })).toHaveValue("");

  sheet = await open();
  await sheet.getByRole("button", { name: "Contacts" }).click();
  await expect(page).toHaveURL(/import=contacts/);
});

test("without username search only the ways that work are offered", async ({ page }) => {
  await openRefined(page, "AddSomeoneSheet", "guest");
  const sheet = page.getByRole("dialog", { name: "Add someone" });
  await expect(sheet.getByRole("button", { name: "By hand" })).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Contacts" })).toBeVisible();
  await expect(sheet.getByRole("textbox")).toHaveCount(0);
  await expect(sheet.getByRole("button", { name: /^(Username|Add)$/ })).toHaveCount(0);
});

test("on the app's page the share screen covers the window and closes", async ({ page }) => {
  await page.goto(share);
  const pane = page.locator(".share-dialog");
  await expect(pane.locator(".share-code img")).toBeVisible();
  await expect.poll(async () => pane.boundingBox()).toEqual({ x: 0, y: 0, ...page.viewportSize()! });
  await page.getByRole("button", { name: "Close share profile" }).click();
  await expect(pane).toHaveCount(0);
});
