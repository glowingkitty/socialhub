import { expect, test, type Locator } from "@playwright/test";
import { enrollAuthenticator, account, logIn, signUp } from "./backend";
import { proofCaptions } from "./proof";

test("guests can browse and dismiss signup @phone", async ({ page }, info) => {
  const captions = proofCaptions(info);
  await page.route("**/api/public/preview", (route) => route.fulfill({ json: {
    people: [
      { id: "one", username: "ana", name: "Ana", city: "Berlin" },
      { id: "two", username: "bea", name: "Bea", city: "Berlin" },
      ...Array.from({ length: 17 }, (_, index) => ({ id: `person-${index}`, username: `person${index}`, name: `Person ${index}`, city: "Berlin" })),
    ],
    posts: [{ id: "post", username: "ana", text: "Coffee in Berlin", created_at: "2026-11-24T10:00:00Z" }],
  } }));
  await page.route("**/api/public/posts/post/replies", (route) => route.fulfill({ json: {
    replies: [{ id: "reply", author: "bea", text: "I found a good spot." }],
  } }));
  await page.goto("/#people");
  await expect(page.getByRole("heading", { name: "SocialHub" })).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page.getByRole("button", { name: "Your profile", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Guest profile" })).toBeVisible();
  await page.getByRole("region", { name: "Profile details" }).getByRole("button", { name: "Back to people" }).click();
  await expect(page.getByRole("button", { name: "View Ana's profile" })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  const sampleCard = page.locator(".people-grid .profile-card").filter({ has: page.locator(".dummy-label-overlay") }).first();
  await expect(sampleCard).toBeVisible();
  await expect(sampleCard.locator(".dummy-label-overlay")).toHaveText("Dummy");
  await expect(page.getByRole("button", { name: "View Ana's profile" }).locator(".dummy-label")).toHaveCount(0);
  await expect(page.getByRole("heading", { name: "Berlin" }).first()).toBeVisible();
  await page.screenshot({ path: info.outputPath("guest-people.png") });
  captions.endStep("Open People as a guest and browse public profile cards.");
  expect(await page.locator(".guest-intro").evaluate((element) => element.getBoundingClientRect().top)).toBe(0);
  const controls = page.locator(".app-header button:visible").first();
  const controlBox = await controls.boundingBox();
  const bannerBox = await page.locator(".guest-intro").boundingBox();
  expect(controlBox!.y).toBeGreaterThanOrEqual(bannerBox!.y);
  expect(controlBox!.y + controlBox!.height).toBeLessThan(bannerBox!.y + bannerBox!.height);
  await sampleCard.scrollIntoViewIfNeeded();
  await expect.poll(() => page.locator(".guest-intro").evaluate((element) => element.getBoundingClientRect().bottom)).toBeLessThanOrEqual(0);
  await expect(sampleCard).toBeVisible();
  captions.endStep("Scroll past the banner to clearly labeled dummy profiles.");
  await page.getByRole("button", { name: "View Ana's profile" }).click();
  await expect(page.getByRole("region", { name: "Profile details" }).getByRole("heading", { name: "Ana" })).toBeVisible();
  await page.keyboard.press("Escape");
  await sampleCard.click();
  const sampleProfile = page.getByRole("region", { name: "Profile details" });
  await expect(sampleProfile.locator(".portrait-wrap .dummy-label-overlay")).toHaveText("Dummy");
  await expect(sampleProfile.getByRole("button", { name: "Message", exact: true })).toHaveCount(0);
  await sampleProfile.getByRole("button", { name: "Back to people" }).click();
  await page.getByRole("button", { name: "Sign up", exact: true }).click();
  const signup = page.getByRole("dialog", { name: "SocialHub account" });
  await expect(signup.getByRole("form", { name: "Sign up" })).toBeVisible();
  expect((await signup.boundingBox())!.height).toBeLessThan(390);
  const close = await signup.getByRole("button", { name: "Close" }).boundingBox();
  expect({ width: close!.width, height: close!.height }).toEqual({ width: 44, height: 44 });
  await page.screenshot({ path: info.outputPath("guest-signup.png") });
  captions.endStep("Open signup only after choosing the banner button.");
  await page.getByRole("dialog", { name: "SocialHub account" }).getByRole("button", { name: "Close" }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page.getByRole("navigation", { name: "Main navigation" }).getByRole("link", { name: "Posts" }).click();
  await expect(page.getByText("Coffee in Berlin")).toBeVisible();
  const publicPost = page.locator(".post-feed article[data-component=PostCard]").filter({ hasText: "Coffee in Berlin" });
  await expect(publicPost).toBeVisible();
  await expect(publicPost.locator(".dummy-label")).toHaveCount(0);
  await publicPost.locator('[data-post-action="comments"]').click();
  const comments = publicPost.getByRole("region", { name: "Comments" });
  await expect(comments.getByText("I found a good spot.")).toBeVisible();
  await expect(comments.getByRole("textbox", { name: "Add a comment" })).toHaveCount(0);
  await comments.getByRole("button", { name: "Sign up to comment" }).click();
  await expect(signup.getByRole("form", { name: "Sign up" })).toBeVisible();
  await signup.getByRole("button", { name: "Close" }).click();
  const dummyPost = page.locator('[data-post-id="repair-cafe-update"]').first();
  await dummyPost.locator('[data-post-action="comments"]').click();
  await expect(dummyPost.getByText("I’ll bring my bike light and its charger this time.")).toBeVisible();
  await expect(dummyPost.getByRole("button", { name: "Sign up to comment" })).toBeVisible();
  const samplePosts = page.locator(".section-list article[data-component=PostCard]");
  await expect(samplePosts.first().locator(".dummy-label")).toHaveText("Dummy");
  expect(await samplePosts.locator(".dummy-label").count()).toBe(await samplePosts.count());
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  for (const section of ["Events", "Spaces"]) {
    await nav.getByRole("link", { name: section }).click();
    const cards = page.locator(".collection-card-list button[data-component=GatheringCard]");
    await expect(cards.first().locator(".dummy-label")).toHaveText("Dummy");
    expect(await cards.locator(".dummy-label").count()).toBe(await cards.count());
    await expect(page.getByRole("heading", { name: "Dummy data", exact: true })).toHaveCount(0);
  }
  captions.endStep("Close signup and keep browsing recent public posts.");
  await captions.save();
});

test("guests can edit contacts, exchange encrypted messages and upgrade the same identity @phone", async ({ page, browser }, info) => {
  const captions = proofCaptions(info);
  const other = await browser.newPage({ viewport: { width: 1440, height: 900 }, isMobile: false, hasTouch: false });
  try {
    await page.goto("/#people");
    await page.getByRole("button", { name: "Add contact", exact: true }).click();
    await page.getByRole("button", { name: "Add a contact manually" }).click();
    await page.getByRole("textbox", { name: "Name", exact: true }).fill("Ari Guest");
    await page.getByRole("button", { name: "Save contact", exact: true }).click();
    await expect(page.getByRole("button", { name: "Message", exact: true })).toBeVisible();
    await page.getByRole("button", { name: /edit contact/i }).click();
    await page.getByRole("textbox", { name: "Name", exact: true }).fill("Ari Edited");
    await page.getByRole("button", { name: /save changes|save contact/i }).click();
    await expect(page.getByRole("heading", { name: "Ari Edited" })).toBeVisible();
    captions.endStep("Create and edit a private contact before signing up.");

    await page.goto("/#people");
    await expect(page.getByRole("button", { name: "Sign up to sync" })).toBeVisible();
    await page.screenshot({ path: info.outputPath("guest-sync.png") });
    await page.getByRole("button", { name: /Ari Edited/ }).click();
    await page.getByRole("button", { name: "Edit contact" }).click();
    await page.getByRole("button", { name: "Scan SocialHub QR" }).click();
    await expect(page.getByRole("textbox", { name: "Search SocialHub username" })).toHaveCount(0);

    await other.goto("/#people");
    await other.getByRole("button", { name: "Add contact", exact: true }).click();
    const people = other.getByRole("complementary", { name: "People", exact: true });
    await expect(people.getByRole("button", { name: "Sign up", exact: true })).toBeVisible();
    await expect(people.locator(".profile-card").first()).toBeVisible();
    expect((await people.boundingBox())?.width).toBe(430);
    await expect(other.getByTestId("contact-desktop-panel")).toBeVisible();
    await expect(other.getByRole("textbox", { name: "Search SocialHub username" })).toHaveCount(0);
    await other.screenshot({ path: info.outputPath("guest-add-contact.png") });
    await other.getByRole("link", { name: "Close add contact" }).click();
    await other.getByRole("button", { name: "Share your profile", exact: true }).click();
    await expect(other.getByRole("heading", { name: "Share your QR" })).toBeVisible();
    const qr = other.getByRole("img", { name: "My SocialHub QR code" });
    await expect(qr).toBeVisible();
    const image = await qr.getAttribute("src");
    expect(image).toMatch(/^data:image\/png;base64,/);
    await page.getByLabel("Scan QR from a photo", { exact: true }).setInputFiles({
      name: "socialhub-qr.png", mimeType: "image/png", buffer: Buffer.from(image!.split(",")[1], "base64"),
    });
    await expect(page.getByText("Connection request sent. You can chat after they accept.")).toBeVisible();
    await other.getByRole("button", { name: /Accept request from Guest/ }).click();
    await other.getByRole("button", { name: "Close sharing" }).click();
    await other.goto("/#chats");
    await page.getByRole("button", { name: "Save contact", exact: true }).click();
    await page.getByRole("button", { name: "Message", exact: true }).click();
    await expect(page.getByText("End-to-end encrypted conversation")).toBeVisible();
    await page.getByRole("textbox", { name: "Message", exact: true }).fill("Encrypted hello from Ari’s contact");
    await page.getByRole("button", { name: "Send", exact: true }).click();
    await expect(page.getByRole("log", { name: "Messages" }).getByText("Encrypted hello from Ari’s contact")).toBeVisible();
    await expect(other.getByRole("button", { name: "Connect for encrypted chat" })).toHaveCount(0);
    await other.getByRole("button", { name: /^Open conversation with Guest / }).first().click();
    await expect(other.getByRole("log", { name: "Messages" }).getByText("Encrypted hello from Ari’s contact")).toBeVisible();
    await page.screenshot({ path: info.outputPath("guest-encrypted-chat.png") });
    captions.endStep("Confirm an in-person connection and send an encrypted message to a second guest.");

    const a = account("guestupgrade");
    await signUp(page, a);
    await expect(page.getByRole("button", { name: /Ari Edited/ }).first()).toBeVisible();
    await page.getByRole("button", { name: "Add contact", exact: true }).click();
    await expect(page.getByRole("textbox", { name: "Search SocialHub username" })).toHaveCount(0);
    await page.goto("/#chats");
    await page.getByRole("button", { name: /^Open conversation with Guest / }).first().click();
    await expect(page.getByRole("log", { name: "Messages" }).getByText("Encrypted hello from Ari’s contact")).toBeVisible();
    const secret = await enrollAuthenticator(page);
    const fresh = await browser.newPage();
    try {
      await logIn(fresh, a, secret);
      await expect(fresh.getByRole("button", { name: /Ari Edited/ }).first()).toBeVisible();
    } finally {
      await fresh.close();
    }
    captions.endStep("Upgrade to a verified account. The contact syncs and the existing encrypted conversation stays accessible.");
    await captions.save();
  } finally {
    await other.close();
  }
});

test("pinching photo and video previews opens fullscreen media without zooming the page @phone", async ({ page }) => {
  await page.route("**/api/public/preview", (route) => route.fulfill({ json: { people: [], posts: [] } }));
  await page.goto("/#posts");

  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  const stage = viewer.getByRole("group", { name: "Fullscreen media surface" });
  const session = await page.context().newCDPSession(page);

  async function pinch(target: Locator) {
    await target.scrollIntoViewIfNeeded();
    const rect = (await target.boundingBox())!;
    const x = Math.round(rect.x + rect.width / 2);
    const y = Math.round(Math.min(700, Math.max(120, rect.y + rect.height / 2)));
    const points = (halfWidth: number) => [
      { x: x - halfWidth, y, id: 1 },
      { x: x + halfWidth, y, id: 2 },
    ];
    await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(28) });
    await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(66) });
    await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  }

  try {
    const photo = page.locator('[data-post-id="drawing"]').getByRole("button", { name: "Open photo fullscreen" });
    await pinch(photo);
    await expect(viewer).toBeVisible();
    await expect(stage).toHaveAttribute("data-zoom", "1");
    await pinch(stage);
    await expect.poll(() => stage.getAttribute("data-zoom").then(Number)).toBeGreaterThan(1.5);
    await page.keyboard.press("Escape");
    await expect(viewer).toHaveCount(0);

    await page.locator(".app-shell > .grid-fab").click();
    const video = page.locator('button.post-grid-tile[data-post-id="studio-motion"]');
    await pinch(video);
    await expect(viewer).toBeVisible();
    await expect(stage).toHaveAttribute("data-zoom", "1");
    await expect(viewer.getByRole("button", { name: /^(Play|Pause) video$/ })).toBeVisible();
    expect(await page.evaluate(() => window.visualViewport?.scale)).toBe(1);
  } finally {
    await session.detach();
  }
});
