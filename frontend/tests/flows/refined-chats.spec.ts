import { expect, test, type Page } from "@playwright/test";
import { settled } from "../settle";

// The refined Chats area (docs/ui/refined: R2ChatsC, PhChat, MacChats, R2Emoji, PhRec, PhProjChat).
const phone = (page: Page) => page.viewportSize()!.width < 700;
const chat = async (page: Page, id = "lena") => {
  await page.goto(`/chats?panel=chat%3A${id}&design=refined&theme=dark`);
  await expect(page.locator(".chat-start")).toBeVisible();
  await settled(page);
};
const field = (page: Page) => page.locator(".conversation textarea[data-composer-input]");

test("the list: your turn first, then this week, then earlier", async ({ page }) => {
  await page.goto("/chats?design=refined&theme=dark");
  await expect(page.locator(".conversation-list h2:visible")).toHaveText(["Your turn", "This week", "Earlier"]);
  await expect(page.locator(".conversation-list h1")).toHaveCount(1);
  const card = page.locator(".your-turn .chat-item");
  await expect(card).toContainText("Christopher");
  await expect(page.locator(".chat-items").nth(1)).not.toContainText("Christopher");
  const reply = page.getByRole("button", { name: "Reply to Christopher" });
  expect(await reply.boundingBox()).toMatchObject({ width: 48, height: 48 });
  await reply.click();
  await expect(page).toHaveURL(/panel=chat(:|%3A)christopher/);
  await expect(field(page)).toBeFocused();
});

test("someone to catch up with: say hi opens the chat, the other choices stand behind the menu", async ({ page }) => {
  await chat(page);
  await field(page).fill("See you soon");
  await page.getByRole("button", { name: "Send" }).click();
  await expect(page.locator(".own .bubble").last()).toContainText("See you soon");
  await page.goto("/chats?design=refined&theme=dark");
  await expect(page.locator(".your-turn")).toBeVisible();
  // Three weeks of silence later.
  await page.clock.setFixedTime(Date.now() + 21 * 86_400_000);
  await page.reload();
  const card = page.getByTestId("catch-up-card");
  await expect(card.getByRole("heading")).toHaveText("Time to catch up?");
  // Nobody who already waits under "Your turn".
  await expect(card).not.toContainText("Christopher");
  const name = await card.locator("strong").innerText();
  await card.getByRole("button", { name: `More choices for ${name}` }).click();
  await expect(page.getByRole("menuitem")).toHaveText(["We’re in touch", "Not now", `Stop catch-up reminders for ${name}`]);
  await page.keyboard.press("Escape");
  await card.getByRole("button", { name: "Say hi" }).click();
  await expect(field(page)).toHaveAttribute("placeholder", `Message ${name}`);
});

test("an open chat: where you met, no second name, messages and field in one column", async ({ page }) => {
  await chat(page);
  const start = page.getByTestId("chat-start");
  await expect(start).toContainText("You met here in June 2025");
  await expect(start).toContainText("Neighbourhood Garden");
  await expect(start).not.toContainText("Lena");
  await expect(page.locator(".chat-day").first()).toHaveText("Yesterday");
  await expect(field(page)).toHaveAttribute("placeholder", "Message Lena");
  // Call, then the chat's details; both by name.
  const call = (await page.getByTestId("chat-call").boundingBox())!;
  const more = (await page.getByRole("button", { name: "Chat info" }).boundingBox())!;
  expect(call).toMatchObject({ width: 44, height: 44 });
  expect(more.x).toBeGreaterThan(call.x);
  const list = (await page.locator(".messages").boundingBox())!;
  const own = (await page.locator(".own .bubble").last().boundingBox())!;
  const mic = (await page.getByRole("button", { name: "Record a voice message" }).boundingBox())!;
  expect(mic).toMatchObject({ width: 48, height: 48 });
  if (phone(page)) {
    await expect(page.getByRole("navigation", { name: "Main navigation" })).toBeVisible();
    expect(list.x + list.width - own.x - own.width).toBe(16);
  } else {
    expect(own.x + own.width).toBe(mic.x + mic.width);
    // The x closes the chat; the list stays.
    const close = page.getByRole("button", { name: "Back to chats" });
    await expect(close.locator("[data-lucide='x']")).toBeVisible();
    await close.click();
    await expect(page.locator(".context-pane")).toHaveCount(0);
  }
});

test("emoji and stickers stand behind one button", async ({ page }) => {
  await chat(page);
  await page.getByRole("button", { name: "Show emoji and stickers" }).click();
  const panel = page.getByRole("region", { name: "Emoji and stickers" });
  await expect(panel).toBeVisible();
  await settled(page);
  const box = (await panel.boundingBox())!;
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  if (phone(page)) {
    // In the keyboard's place: the whole width down to the edge, the tab bar steps aside.
    expect(box).toMatchObject({ x: 0, width: 390, height: 380, y: 844 - 380 });
    await expect(nav).toBeHidden();
  } else {
    const input = (await page.locator(".input-wrap").boundingBox())!;
    expect(box.x + box.width).toBe(input.x + input.width);
    expect(input.y - box.y - box.height).toBe(16);
  }
  await panel.getByRole("button", { name: "Search emoji" }).click();
  await panel.getByRole("searchbox").fill("pizza");
  await panel.locator(".emoji-cell").first().click();
  await expect(field(page)).toHaveValue("🍕");
  await panel.getByRole("button", { name: "Close" }).click();
  await expect(panel.getByRole("toolbar")).toBeVisible();
  await panel.getByRole("tab", { name: "Stickers" }).click();
  await panel.locator(".sticker-cell").first().click();
  await expect(page.locator(".own .bubble.sticker")).toHaveCount(1);
  await page.keyboard.press("Escape");
  await expect(panel).toBeHidden();
  await expect(nav).toBeVisible();
});

test("a mentioned project shows its picture and name once and opens", async ({ page }) => {
  await chat(page);
  await field(page).fill("@sketch");
  await page.getByRole("option", { name: /An open sketchbook/ }).click();
  await field(page).press("End");
  await page.keyboard.type("I’ve seen your project");
  await page.getByRole("button", { name: "Send" }).click();
  const bubble = page.locator(".bubble.has-project");
  await expect(bubble.locator("p")).toHaveText("I’ve seen your project");
  await expect(bubble.getByText("An open sketchbook")).toHaveCount(1);
  await expect(bubble.locator("img")).toHaveCount(1);
  await bubble.getByRole("button", { name: "Open project An open sketchbook" }).click();
  await expect(page).toHaveURL(/panel=project/);
});

test("the camera stands behind the plus", async ({ page }) => {
  await page.addInitScript(() => {
    navigator.mediaDevices.enumerateDevices = async () => [{ kind: "videoinput", deviceId: "c", groupId: "", label: "", toJSON: () => ({}) }] as MediaDeviceInfo[];
  });
  await chat(page);
  await expect(page.locator(".composer .camera")).toHaveCount(0);
  await page.locator(".composer-action-toggle").click();
  await expect(page.locator(".composer-action-options").getByRole("button").first()).toHaveAttribute("aria-label", "Take a photo or video");
});

test("the filter narrows the list, search has its own bar", async ({ page }) => {
  await page.goto("/chats?design=refined&theme=dark");
  await expect(page.locator(".your-turn")).toBeVisible();
  await page.getByRole("button", { name: "Search and filter" }).click();
  const sheet = page.getByRole("dialog", { name: "Filter chats" });
  await sheet.locator("[data-choice='groups']").click();
  await expect(sheet.getByRole("radio", { name: "Groups" })).toBeChecked();
  await sheet.locator("[data-choice='unread']").click();
  await page.screenshot({ path: `test-results/refined/app/chat-filter-${test.info().project.name}.png` });
  await sheet.getByRole("button", { name: "Show results" }).click();
  await expect(sheet).toBeHidden();
  await expect(page.locator(".conversation-list .chat-item")).toHaveCount(1);
  await expect(page.locator(".filtered-hint")).toContainText("Groups · Unread");
  await page.locator(".filtered-hint button").click();
  await expect(page.locator(".conversation-list .chat-item")).toHaveCount(4);
  await page.getByRole("button", { name: "Search this section" }).click();
  await page.getByRole("searchbox").first().fill("sofia");
  await page.screenshot({ path: `test-results/refined/app/chat-search-${test.info().project.name}.png` });
  await expect(page.locator(".conversation-list .chat-item")).toHaveCount(1);
});

test("the recording box: x, wave, time and send; x throws it away", async ({ page, context }) => {
  await context.grantPermissions(["microphone"]).catch(() => {});
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const audio = new AudioContext(), tone = audio.createOscillator(), out = audio.createMediaStreamDestination();
      tone.connect(out); tone.start();
      return out.stream;
    };
  });
  await chat(page);
  await page.getByRole("button", { name: "Record a voice message" }).click();
  const box = page.locator(".composer .voice-strip, .voice-strip").first();
  await expect(box).toBeVisible();
  expect(await page.locator(".voice-cancel").boundingBox()).toMatchObject({ width: 56, height: 56 });
  await page.locator(".voice-cancel").click();
  await expect(field(page)).toBeVisible();
  await expect(page.locator(".own .bubble.voice")).toHaveCount(0);
});

test("a chat under Your turn has its actions beside the reply button", async ({ page }) => {
  test.skip(page.viewportSize()!.width < 900, "hover is a desktop interaction; phones swipe the row");
  await page.goto("/chats?design=refined&theme=dark");
  const row = page.locator('.your-turn .chat-swipe-row[data-chat-id="christopher"]');
  await row.hover();
  const more = (await row.getByRole("button", { name: "More actions for Christopher" }).boundingBox())!;
  const reply = (await row.getByRole("button", { name: "Reply to Christopher" }).boundingBox())!;
  expect(more.x + more.width).toBeLessThanOrEqual(reply.x);
  await page.screenshot({ path: "test-results/refined/app/chat-your-turn-hover.png" });
  await row.getByRole("button", { name: "More actions for Christopher" }).click();
  await page.getByRole("menuitem", { name: "Remind…" }).click();
  await page.getByRole("dialog", { name: "Remind me about Christopher" }).getByRole("button", { name: "In 1 hour" }).click();
  const chip = (await row.locator(".row-reminder").boundingBox())!;
  const again = (await row.getByRole("button", { name: "Reply to Christopher" }).boundingBox())!;
  expect(chip.x + chip.width <= again.x || chip.y >= again.y + again.height || chip.y + chip.height <= again.y).toBe(true);
  // The reminder has its own line below the text.
  const text = (await row.locator(".excerpt").boundingBox())!;
  expect(chip.y).toBeGreaterThanOrEqual(text.y + text.height - 1);
  await page.screenshot({ path: "test-results/refined/app/chat-your-turn-reminder.png" });
});

test("the message field keeps room at watch size, and its hint stays on one line", async ({ page }) => {
  test.skip(test.info().project.name !== "phone", "sets its own sizes");
  for (const [width, height, least] of [[162, 197, 27], [208, 248, 60], [320, 640, 110]] as const) {
    await page.setViewportSize({ width, height });
    await page.goto("/chats?panel=chat%3Amakers&design=refined&theme=dark");
    const box = (await field(page).boundingBox())!;
    expect(box.width).toBeGreaterThanOrEqual(least);
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
    expect(await field(page).evaluate((node) => getComputedStyle(node, "::placeholder").whiteSpace)).toBe("nowrap");
    const mic = (await page.locator(".composer .mic").boundingBox())!;
    expect(mic.x).toBeGreaterThanOrEqual(box.x + box.width);
    expect(mic.x + mic.width).toBeLessThanOrEqual(width);
    // Writing and sending works at this size.
    await field(page).fill(`Hello at ${width}`);
    await field(page).press("Enter");
    await expect(page.getByRole("log", { name: "Messages" }).getByText(`Hello at ${width}`)).toBeVisible();
  }
});

test("a pinned chat stands above everything else", async ({ page }) => {
  await page.goto("/chats?design=refined&theme=dark");
  await page.getByRole("button", { name: /^Open conversation with Sofia/ }).click({ button: "right" });
  await page.getByRole("menuitem", { name: "Pin" }).click();
  await expect(page.locator(".pinned-chats .chat-item")).toContainText("Sofia");
  await expect(page.locator(".conversation-list .chat-item").first()).toContainText("Sofia");
  await expect(page.locator(".conversation-list .chat-item").filter({ hasText: "Sofia" })).toHaveCount(1);
  await expect(page.locator(".conversation-list h2:visible")).toHaveText(["Your turn", "This week"]);
  await page.screenshot({ path: `test-results/refined/app/chat-pinned-${test.info().project.name}.png` });
});

test("without the switch the chat keeps its look", async ({ page }) => {
  await page.goto("/chats?panel=chat%3Alena&design=current");
  await expect(page.locator(".chat-start-who")).toBeVisible();
  await expect(page.locator(".chat-day, .met-card, .your-turn")).toHaveCount(0);
  await expect(field(page)).toHaveAttribute("placeholder", "Write a message…");
});
