import { expect, test, type Page } from "@playwright/test";

/**
 * Sharing into SocialHub through the installed web app's share target
 * (docs/specs/share-extension.md). The service worker keeps the POSTed form in the
 * `socialhub-share` cache and opens `/?share=<id>`; this spec puts a form there the same way.
 */
async function share(page: Page, fields: Record<string, string>, files: { name: string; type: string; base64: string }[] = []) {
  await page.goto("/#chats");
  const id = await page.evaluate(async ({ fields, files }) => {
    const form = new FormData();
    for (const [name, value] of Object.entries(fields)) form.set(name, value);
    for (const file of files) {
      const bytes = Uint8Array.from(atob(file.base64), (c) => c.charCodeAt(0));
      form.append("files", new File([bytes], file.name, { type: file.type }));
    }
    const key = crypto.randomUUID();
    await (await caches.open("socialhub-share")).put(`/share-target/${key}`, new Response(form));
    return key;
  }, { fields, files });
  await page.goto(`/?share=${id}#chats`);
  const sheet = page.getByRole("dialog", { name: "Share to SocialHub" });
  await expect(sheet).toBeVisible();
  await expect(page).not.toHaveURL(/share=/);
  return sheet;
}

// A generated 1×1 PNG (no external media).
const PIXEL = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";

/** A microphone made of an oscillator, so headless browsers can record (as chat-files.spec.ts). */
async function fakeMicrophone(page: Page) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      const dest = ctx.createMediaStreamDestination();
      osc.frequency.value = 220;
      osc.connect(dest);
      osc.start();
      return dest.stream;
    };
  });
}

test("a shared link goes to a chat found by search, with a message, and arrives with its card", async ({ page }) => {
  const sheet = await share(page, { title: "Balcony tomatoes", url: "https://example.org/balcony-tomatoes" });
  await expect(sheet.getByText("Balcony tomatoes")).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Chat", exact: true })).toHaveAttribute("aria-pressed", "true");
  // One list (no separate suggested or recent sections); nothing to send before a chat is chosen.
  await expect(sheet.getByRole("heading", { name: "Suggested" })).toHaveCount(0);
  await expect(sheet.getByRole("list", { name: "Search chats, groups and channels" })).toHaveCount(1);
  await expect(sheet.getByRole("button", { name: "Send", exact: true })).toHaveCount(0);
  await sheet.getByRole("searchbox", { name: "Search chats, groups and channels" }).fill("christ");
  await sheet.getByRole("button", { name: /^Christopher, / }).click();
  // Chosen: the message, the microphone and Send sit in the sheet's footer.
  const footer = sheet.locator(".bottom-sheet-footer");
  await expect(footer.getByRole("button", { name: "Record a voice message" })).toBeVisible();
  await footer.getByRole("textbox", { name: "Add a message (optional)" }).fill("Look at this");
  await expect(footer.getByRole("button", { name: "Record a voice message" })).toHaveCount(0);
  await footer.getByRole("button", { name: "Send", exact: true }).click();
  await expect(sheet).toBeHidden();
  const chat = page.getByRole("region", { name: "Conversation with Christopher", exact: true });
  const log = chat.getByRole("log", { name: "Messages" });
  await expect(log).toContainText("Look at this");
  // The link is its own message with the card the sharing app's title made on this device.
  const card = log.locator('[data-component="ChatLinkCard"]').last();
  await expect(card).toContainText("Balcony tomatoes");
  await expect(card).toContainText("example.org");
});

test("a voice message recorded in the share sheet is sent to the chat", async ({ page }) => {
  await fakeMicrophone(page);
  const sheet = await share(page, { title: "Balcony tomatoes", url: "https://example.org/balcony-tomatoes" });
  await sheet.getByRole("searchbox", { name: "Search chats, groups and channels" }).fill("christ");
  await sheet.getByRole("button", { name: /^Christopher, / }).click();
  await sheet.getByRole("button", { name: "Record a voice message" }).click();
  const timer = sheet.getByRole("timer", { name: "Recording time" });
  await expect(timer).toHaveText(/0:0[1-9]/, { timeout: 10_000 });
  await expect(sheet.getByRole("button", { name: "Cancel recording" })).toBeVisible();
  await sheet.getByRole("button", { name: "Send", exact: true }).click();
  await expect(sheet).toBeHidden();
  const log = page.getByRole("region", { name: "Conversation with Christopher", exact: true }).getByRole("log", { name: "Messages" });
  await expect(log.locator(".cf-voice").last()).toBeVisible({ timeout: 10_000 });
  await expect(log.locator('[data-component="ChatLinkCard"]').last()).toContainText("Balcony tomatoes");
});

test("a search with no match says so", async ({ page }) => {
  const sheet = await share(page, { text: "Remember the snacks" });
  await sheet.getByRole("searchbox", { name: "Search chats, groups and channels" }).fill("zzzz");
  await expect(sheet.getByRole("status")).toHaveText("No chats match “zzzz”.");
  await expect(sheet.getByRole("button", { name: "New event" })).toBeDisabled();
});

test("text and a photo open the post composer prefilled", async ({ page }) => {
  const sheet = await share(page, { text: "From the weekend" }, [{ name: "IMG_0412.png", type: "image/png", base64: PIXEL }]);
  await expect(sheet.getByText("IMG_0412.png")).toBeVisible();
  await sheet.getByRole("button", { name: "New post", exact: true }).click();
  await sheet.getByRole("button", { name: "Continue", exact: true }).click();
  const composer = page.getByRole("dialog", { name: "Create post" });
  await expect(composer).toBeVisible();
  await expect(composer.locator("textarea").first()).toHaveValue("From the weekend");
});

test("an event page link opens the event composer with the link and title", async ({ page }) => {
  const sheet = await share(page, { title: "Winter makers meetup", text: "https://lu.ma/winter-makers" });
  await expect(sheet.getByTestId("share-event-page")).toHaveText(/Looks like an event page/);
  await expect(sheet.getByRole("button", { name: "New event", exact: true })).toHaveAttribute("aria-pressed", "true");
  await sheet.getByRole("button", { name: "Continue", exact: true }).click();
  const composer = page.locator('[data-component="EventComposer"]');
  await expect(composer).toBeVisible();
  await expect(composer.getByTestId("event-prefill-note")).toBeVisible();
  await expect(composer.getByRole("textbox", { name: "Event name" })).toHaveValue("Winter makers meetup");
  await expect.poll(() => composer.locator('input[type="url"]').evaluateAll((inputs) => inputs.map((input) => (input as HTMLInputElement).value)))
    .toContain("https://lu.ma/winter-makers");
});
