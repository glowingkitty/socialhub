import { expect, test, type Locator } from "@playwright/test";
import { enrollAuthenticator, account, logIn, signUp } from "./backend";
import { proofCaptions } from "./proof";
import { revealPost } from "../helpers";

test("guests can browse and dismiss signup @phone", async ({ page }, info) => {
  const captions = proofCaptions(info);
  // People come from the public directory (docs/specs/message-requests.md), posts from the preview.
  const entry = (id: string, username: string, name: string) => ({
    id, username, name, city: "Berlin", distance_km: 0, photo_version: null, background_version: null, background_crop: null, message_requests: true,
  });
  await page.route("**/api/public/people?*", (route) => route.fulfill({ json: {
    people: [
      entry("one", "ana", "Ana"),
      entry("two", "bea", "Bea"),
      ...Array.from({ length: 17 }, (_, index) => entry(`person-${index}`, `person${index}`, `Person ${index}`)),
    ],
    next_offset: null,
  } }));
  await page.route("**/api/public/preview", (route) => route.fulfill({ json: {
    people: [],
    posts: [{ id: "post", username: "ana", text: "Coffee in Berlin", created_at: "2026-11-24T10:00:00Z" }],
  } }));
  await page.route("**/api/public/posts/post/replies", (route) => route.fulfill({ json: {
    replies: [{ id: "reply", author: "bea", text: "I found a good spot." }],
  } }));
  await page.goto("/#people");
  await expect(page.getByRole("heading", { name: "SocialHub" })).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  // The profile button is the round person glyph (no "GU"/"Guest" text). Tapping it asks for a
  // username and consent first; "Not now" leaves without creating any device identity.
  const deviceRequests: string[] = [];
  page.on("request", (request) => { if (request.url().includes("/auth/device/")) deviceRequests.push(request.url()); });
  const profileButton = page.getByRole("button", { name: "Your profile", exact: true });
  await expect(profileButton.getByTestId("profile-person-icon")).toBeVisible();
  await expect(profileButton.locator("img")).toHaveCount(0);
  await expect(page.locator(".app-header")).not.toContainText(/\bGU\b|Guest/);
  await profileButton.click();
  const sheet = page.getByRole("dialog", { name: "Your profile" });
  await expect(sheet.getByRole("checkbox", { name: /I’m 16 or older and accept the Terms of Use and the Privacy Policy/ })).not.toBeChecked();
  await sheet.getByRole("button", { name: "Not now" }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(page.getByRole("region", { name: "Profile details" })).toHaveCount(0);
  expect(await page.evaluate(() => localStorage.getItem("socialhub-consent"))).toBeNull();
  expect(deviceRequests).toEqual([]);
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
  // The feed is paged and windowed: show the dummy post's page and scroll its card in.
  const dummyPost = await revealPost(page, "repair-cafe-update");
  await dummyPost.locator('[data-post-action="comments"]').click();
  await expect(dummyPost.getByText("I’ll bring my bike light and its charger this time.")).toBeVisible();
  await expect(dummyPost.getByRole("button", { name: "Sign up to comment" })).toBeVisible();
  const samplePosts = page.locator(".section-list article[data-component=PostCard]");
  await expect(samplePosts.first().locator(".dummy-label")).toHaveText("Dummy");
  expect(await samplePosts.locator(".dummy-label").count()).toBe(await samplePosts.count());
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  // Events and Communities show the live public catalog only, no samples (25e3762e, a30172fb).
  for (const section of ["Events", "Communities"]) {
    await nav.getByRole("link", { name: section }).click();
    const cards = page.locator(".collection-card-list button[data-component=GatheringCard]");
    await expect(cards.first().or(page.getByText(`There are no ${section.toLowerCase()} yet.`, { exact: true }))).toBeVisible();
    await expect(cards.locator(".dummy-label")).toHaveCount(0);
    await expect(page.getByRole("heading", { name: "Dummy data", exact: true })).toHaveCount(0);
  }
  captions.endStep("Close signup and keep browsing recent public posts.");
  await captions.save();
});

test("a guest profile loads the author’s older public posts @phone", async ({ page }) => {
  await page.route("**/api/public/people?*", (route) => route.fulfill({ json: {
    people: [{ id: "one", username: "ana", name: "Ana", city: "Berlin", distance_km: 0, photo_version: null, background_version: null, background_crop: null, message_requests: true }],
    next_offset: null,
  } }));
  await page.route("**/api/public/authors/one/posts", (route) => route.fulfill({ json: {
    posts: [{ id: "older-post", username: "ana", text: "Last week’s gallery opening", created_at: "2026-11-17T10:00:00Z" }],
  } }));
  await page.goto("/#people");
  await page.getByRole("button", { name: "View Ana's profile" }).click();
  const profile = page.getByRole("region", { name: "Profile details" });
  await expect(profile.getByRole("heading", { name: "Ana" })).toBeVisible();
  // The one profile screen; a stranger's public posts open as a list.
  await expect(profile.getByText("Last week’s gallery opening")).toBeVisible();
  // The one profile screen: Message sits in the action row; a guest is told to sign up first
  // (docs/specs/message-requests.md).
  await profile.getByRole("button", { name: "Message", exact: true }).click();
  await expect(page.getByText("Sign up to send message requests.")).toBeVisible();
  await expect(page.getByRole("dialog", { name: "SocialHub account" }).getByRole("form", { name: "Sign up" })).toBeVisible();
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
    // The feed is paged and windowed: show the post's page and scroll its card in.
    const photo = (await revealPost(page, "drawing")).getByRole("button", { name: "Open photo fullscreen" });
    await pinch(photo);
    await expect(viewer).toBeVisible();
    // The opening pinch carries on in the viewer (5d663522, Marco 29 Nov 2026): it starts at the
    // pinch's own scale (66 / 28 px spread), not at fit; the page itself stays unzoomed.
    await expect.poll(() => stage.getAttribute("data-zoom").then(Number)).toBeCloseTo(66 / 28, 2);
    expect(await page.evaluate(() => window.visualViewport?.scale)).toBe(1);
    const opened = Number(await stage.getAttribute("data-zoom"));
    await pinch(stage);
    await expect.poll(() => stage.getAttribute("data-zoom").then(Number)).toBeGreaterThan(opened);
    await page.keyboard.press("Escape");
    await expect(viewer).toHaveCount(0);

    await page.locator(".app-shell > .grid-fab").click();
    await revealPost(page, "studio-motion");
    const video = page.locator('button.post-grid-tile[data-post-id="studio-motion"]');
    await pinch(video);
    await expect(viewer).toBeVisible();
    await expect.poll(() => stage.getAttribute("data-zoom").then(Number)).toBeCloseTo(66 / 28, 2);
    await expect(viewer.getByRole("button", { name: /^(Play|Pause) video$/ })).toBeVisible();
    expect(await page.evaluate(() => window.visualViewport?.scale)).toBe(1);
  } finally {
    await session.detach();
  }
});
