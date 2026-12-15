// "Summarize" in the message menu (Marco, 14 Dec 2026): a long text message, summarised on request with a
// visible progress line, one complete paragraph, the full message on demand, then "Summarize again".
// The on-device model is a stand-in (the proof browser has none): it answers after a short pause.
import { expect } from "@playwright/test";

const MESSAGE = [
  "The workshop moves to Friday because the big room is free then.",
  "We have the big room this time, so we can fit twelve people.",
  "Please set out the tables at five, before the others arrive.",
  "The little lamp is in the cupboard next to the sink.",
  "The key goes back to reception when we leave.",
  "Keep the soldering station unplugged until someone is watching it.",
];

export default async function steps(page, { device, caption, checkpoint }) {
  await page.addInitScript(() => {
    let call = 0;
    Object.defineProperty(globalThis, "Summarizer", {
      value: {
        availability: async () => "available",
        create: async () => {
          await new Promise((resolve) => setTimeout(resolve, 1400));
          return {
            summarize: async () => {
              call += 1;
              await new Promise((resolve) => setTimeout(resolve, 1800));
              return call === 1 ? "The workshop moves to Friday in the big room; please set out the tables at five."
                : "On Friday the workshop is in the big room, and the key goes back to reception afterwards.";
            },
            destroy: () => {},
          };
        },
      },
    });
  });
  await page.reload();
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const prompt = page.getByRole("dialog", { name: "Get notified when Christopher replies" });
  if (await prompt.waitFor({ timeout: 1500 }).then(() => true, () => false)) {
    await prompt.getByRole("button", { name: "Not now" }).click();
    await prompt.waitFor({ state: "hidden" });
  }
  await page.getByRole("textbox", { name: "Message", exact: true }).fill(MESSAGE.join("\n"));
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const log = page.getByRole("log", { name: "Messages" });
  const sent = log.locator(".chat-message-row").filter({ hasText: MESSAGE[5] }).last();
  await expect(sent).toBeVisible();
  const row = log.locator(`.chat-message-row[data-message-id="${await sent.getAttribute("data-message-id")}"]`);
  caption("A long text message: nothing is summarised by itself.");
  await page.waitForTimeout(1200);

  const menu = page.getByRole("dialog", { name: "Message actions" });
  const touch = device === "phone" ? await page.context().newCDPSession(page) : null;
  async function open() {
    const bubble = row.locator(".bubble");
    await bubble.scrollIntoViewIfNeeded();
    if (touch) {
      const box = await bubble.boundingBox();
      await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: box.x + 14, y: box.y + 8 }] });
      await menu.waitFor();
      await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    } else {
      await bubble.click({ button: "right" });
    }
    await menu.waitFor();
  }

  await open();
  caption("Summarize sits after Select text, only with an on-device model.");
  await checkpoint?.("summarize-menu");
  await page.waitForTimeout(1200);
  await menu.getByRole("button", { name: "Summarize", exact: true }).click();
  await expect(row.getByRole("progressbar", { name: "Loading model…" })).toBeVisible();
  caption("The model is loading. Cancel is available.");
  await checkpoint?.("loading-model");
  await expect(row.getByRole("status").filter({ hasText: "Summarising…" })).toBeVisible();
  caption("Summarising… with Cancel while the model works.");
  await checkpoint?.("summarising");
  await expect(row.locator(".message-summary-text")).toBeVisible({ timeout: 10_000 });
  caption("One complete paragraph, labelled as made on this device.");
  await checkpoint?.("summary");
  await page.waitForTimeout(1500);

  await row.getByRole("button", { name: "Show full message" }).click();
  await expect(row.getByText(MESSAGE[5], { exact: false })).toBeVisible();
  caption("The full message is one tap away.");
  await page.waitForTimeout(1200);
  await row.getByRole("button", { name: "Show summary" }).click();

  await open();
  await menu.getByRole("button", { name: "Summarize again", exact: true }).click();
  await expect(row.locator(".message-summary-text")).toHaveText(/key goes back to reception/, { timeout: 10_000 });
  caption("Summarize again replaces it for everyone in the chat.");
  await checkpoint?.("summary-again");
  await page.waitForTimeout(1500);
}
