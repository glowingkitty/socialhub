import { expect, test, type Page } from "@playwright/test";

// The one request stack on People (docs/specs/message-requests.md "One request stack"): message
// requests and "says you've met" in one stack, "1 of N", Report/Block in the card's "…" menu and
// once more right after a decline. Native: PeopleRequestStackTests, MessageRequestsUITests.
const actions = (page: Page) => page.evaluate(() => (window as unknown as { __peopleRequestActions?: string[] }).__peopleRequestActions ?? []);
const stack = (page: Page) => page.getByRole("region", { name: "Requests" });

test("one card at a time: a message request first, labelled, with its first message and 1 of 4", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/dev/preview/PeopleRequests?chrome=0");
  await expect(stack(page)).toBeVisible();
  await expect(page.getByRole("heading", { name: "Wants to message you" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Says you’ve met" })).toHaveCount(0);
  const card = page.getByTestId("message-request-card");
  await expect(card).toHaveCount(1);
  await expect(page.getByTestId("request-card")).toHaveCount(0);
  await expect(card).toHaveAccessibleName("Jonas wants to message you.");
  await expect(card).toHaveAttribute("aria-roledescription", "message request");
  await expect(card).toContainText("Message request · Berlin");
  await expect(page.getByTestId("message-request-text")).toHaveText("Hi! Our Sunday canal loop passes your street. Want to join us this week?");
  await expect(page.getByTestId("request-position")).toContainText("1 of 4");
  await expect(page.getByTestId("request-position").locator("[aria-live=polite]")).toHaveText("Request 1 of 4");
  await expect(page.locator(".request-peek")).toHaveCount(2);
  // No visible Report / Block links: they live in the "…" menu.
  await expect(page.getByRole("button", { name: "Report" })).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Block" })).toHaveCount(0);
  await expect(page.getByRole("button", { name: "More options for Jonas" })).toBeVisible();
  const box = (await card.boundingBox())!;
  const decline = (await page.getByRole("button", { name: "Decline message request from Jonas" }).boundingBox())!;
  const accept = (await page.getByRole("button", { name: "Accept message request from Jonas" }).boundingBox())!;
  expect(decline.x + decline.width).toBeLessThanOrEqual(box.x);
  expect(accept.x).toBeGreaterThanOrEqual(box.x + box.width);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(390);
});

test("the next card moves forward: message requests, then says you've met with where and when", async ({ page }) => {
  await page.goto("/dev/preview/PeopleRequests?chrome=0");
  await page.getByRole("button", { name: "Accept message request from Jonas" }).click();
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Mika/);
  await expect(page.getByTestId("request-position")).toContainText("1 of 3");
  await page.getByRole("button", { name: "Accept message request from Mika" }).click();
  const meet = page.getByTestId("request-card");
  await expect(meet).toHaveAccessibleName("Amina says you’ve met. Scanned your code.");
  await expect(page.getByRole("heading", { name: "Says you’ve met" })).toBeVisible();
  await expect(page.getByTestId("request-met-where")).toHaveText(/^Met at Mauerpark flea market · 2 days ago$/);
  await expect(page.getByTestId("message-request-text")).toHaveCount(0);
  await page.getByRole("button", { name: "We’ve met: accept Amina" }).click();
  // The last card: no count, no pile.
  await expect(meet).toHaveAccessibleName(/^Sam says you’ve met/);
  await expect(page.getByTestId("request-position")).toHaveCount(0);
  await expect(page.locator(".request-peek")).toHaveCount(0);
  await expect(page.getByTestId("request-met-where")).toHaveCount(0);
  expect(await actions(page)).toEqual(["accept:m1", "accept:m2", "accept:r1"]);
});

test("the … menu has Report and Block; Block asks first, then the card leaves", async ({ page }) => {
  await page.goto("/dev/preview/PeopleRequests?chrome=0");
  await page.getByRole("button", { name: "More options for Jonas" }).click();
  const menu = page.getByRole("menu", { name: "More options for Jonas" });
  await expect(menu.getByRole("menuitem")).toHaveText(["Report", "Block"]);
  await menu.getByRole("menuitem", { name: "Block" }).click();
  const ask = page.getByRole("group", { name: "Block Jonas?" });
  await expect(ask).toBeVisible();
  await ask.getByRole("button", { name: "Block" }).click();
  await expect(page.getByText("Jonas is blocked. They can’t send you requests anymore.")).toBeVisible();
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Mika/);
  expect(await actions(page)).toEqual(["decline:m1"]);
});

test("the … menu's Report opens the report dialog for a message request", async ({ page }) => {
  await page.goto("/dev/preview/PeopleRequests?chrome=0");
  await page.getByRole("button", { name: "More options for Jonas" }).click();
  await page.getByRole("menu", { name: "More options for Jonas" }).getByRole("menuitem", { name: "Report" }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
  // The card stays until they decide.
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Jonas/);
});

test("after a decline: the follow-up offers Block and Report once for that person", async ({ page }) => {
  await page.goto("/dev/preview/PeopleRequests?chrome=0");
  await page.getByRole("button", { name: "Decline message request from Jonas" }).click();
  const follow = page.getByRole("group", { name: "Block or report Jonas" });
  await expect(follow).toBeVisible();
  await expect(follow.getByRole("status")).toHaveText("Declined Jonas. You can undo this in Settings. Also block or report them?");
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Mika/);
  await follow.getByRole("button", { name: "Block" }).click();
  await expect(follow).toHaveCount(0);
  await page.getByRole("group", { name: "Block Jonas?" }).getByRole("button", { name: "Block" }).click();
  await expect(page.getByText("Jonas is blocked. They can’t send you requests anymore.")).toBeVisible();
  // Already declined: blocking doesn't decline again, and Mika stays.
  expect(await actions(page)).toEqual(["decline:m1"]);
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Mika/);
});

test("the follow-up stays after the last card and its Report opens the dialog", async ({ page }) => {
  await page.goto("/dev/preview/PeopleRequests?chrome=0&variant=one");
  await expect(page.getByTestId("request-position")).toHaveCount(0);
  await page.getByRole("button", { name: "Decline message request from Jonas" }).click();
  await expect(page.getByTestId("message-request-card")).toHaveCount(0);
  const follow = page.getByRole("group", { name: "Block or report Jonas" });
  await follow.getByRole("button", { name: "Report" }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
});

test("keyboard: arrows decide on the focused card, the … button is reachable by Tab", async ({ page }) => {
  await page.goto("/dev/preview/PeopleRequests?chrome=0&variant=meet");
  const card = page.getByTestId("request-card");
  await card.focus();
  await page.keyboard.press("Tab");
  await expect(page.getByRole("button", { name: "More options for Amina" })).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.getByRole("menu", { name: "More options for Amina" })).toBeVisible();
  await page.keyboard.press("Escape");
  await card.focus();
  await page.keyboard.press("ArrowLeft");
  await expect(card).toHaveAccessibleName(/^Sam/);
  await expect(page.getByRole("group", { name: "Block or report Amina" }).getByRole("status"))
    .toHaveText("Rejected Amina. You can undo this in Settings. Also block or report them?");
  await card.focus();
  await page.keyboard.press("ArrowRight");
  await expect(card).toHaveCount(0);
  expect(await actions(page)).toEqual(["reject:r1", "accept:r2"]);
});

test("swipe right accepts, swipe left declines across both kinds", async ({ page }) => {
  await page.goto("/dev/preview/PeopleRequests?chrome=0");
  async function swipe(testId: string, dx: number) {
    const box = (await page.getByTestId(testId).boundingBox())!;
    const x = box.x + box.width / 2, y = box.y + box.height * 0.7;
    await page.mouse.move(x, y);
    await page.mouse.down();
    for (let i = 1; i <= 8; i++) await page.mouse.move(x + (dx * i) / 8, y + 2);
    await page.mouse.up();
  }
  await swipe("message-request-card", -160);
  await expect(page.getByTestId("message-request-card")).toHaveAccessibleName(/^Mika/);
  await swipe("message-request-card", 160);
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Amina/);
  await swipe("request-card", -160);
  await expect(page.getByTestId("request-card")).toHaveAccessibleName(/^Sam/);
  expect(await actions(page)).toEqual(["decline:m1", "accept:m2", "reject:r1"]);
});

test("a request chat's composer is text only, then waits in place of the composer", async ({ page }) => {
  await page.goto("/dev/preview/RequestComposer?chrome=0");
  await expect(page.getByTestId("request-chat-hint")).toHaveText(
    "Jonas hasn’t met you yet: your first message goes as a request (text only, up to 500 characters).");
  await expect(page.getByRole("textbox").first()).toBeVisible();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page.goto("/dev/preview/RequestComposer?chrome=0&variant=waiting");
  await expect(page.getByTestId("request-chat-waiting")).toHaveText(
    "Request sent · waiting for Jonas. You can write more once they accept.");
  await expect(page.getByRole("textbox")).toHaveCount(0);
});
