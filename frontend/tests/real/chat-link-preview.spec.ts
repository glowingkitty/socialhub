import { expect, test } from "@playwright/test";
import { acceptProfileSheet, account, guestName, signUp } from "./backend";

test("the locally fetched link preview reaches the recipient inside encrypted chat data", async ({ page, browser }) => {
  const owner = account("linkowner");
  const sender = guestName("linkguest");
  const context = await browser.newContext();
  const link = "https://preview.example.com/repair";
  const title = "Synthetic workshop preview 7412";
  try {
    const guest = await context.newPage();
    await signUp(page, owner);
    await page.evaluate(() => Object.defineProperty(navigator.clipboard, "writeText", {
      value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
    }));
    await page.getByRole("button", { name: "Share your profile" }).first().click();
    await page.getByRole("button", { name: "Copy connection link" }).click();
    const qr = await page.locator("html").getAttribute("data-last-copied");
    expect(qr).toMatch(/\/connect#c=v[12]\./); // v2: made on the device (docs/specs/offline-qr.md)
    await guest.goto(qr!);
    await acceptProfileSheet(guest, sender);
    await guest.getByRole("dialog", { name: "Where did you meet?" }).getByRole("button", { name: "Skip", exact: true }).click();
    await guest.getByRole("region", { name: "Profile details" }).getByRole("button", { name: "Message", exact: true }).click();

    let outgoingPreviewRequests = 0;
    let incomingPreviewRequests = 0;
    await page.route("https://preview.example.com/**", (route) => {
      incomingPreviewRequests += 1;
      return route.abort();
    });
    await guest.route(link, (route) => {
      outgoingPreviewRequests += 1;
      expect(route.request().headers().authorization).toBeUndefined();
      expect(route.request().headers().cookie).toBeUndefined();
      return route.fulfill({ contentType: "text/html", headers: { "Access-Control-Allow-Origin": "*" }, body: `<title>${title}</title>` });
    });
    await guest.getByRole("textbox", { name: "Message", exact: true }).fill(link);
    expect(outgoingPreviewRequests).toBe(0);
    await guest.getByRole("button", { name: "Add link preview" }).click();
    await expect(guest.getByRole("button", { name: "Remove link preview" })).toBeVisible();
    const written = guest.waitForRequest((request) =>
      request.method() === "POST" && /\/chats\/[^/]+\/messages$/.test(request.url()));
    await guest.getByRole("button", { name: "Send", exact: true }).click();
    const wire = (await written).postData()!;
    expect(wire).not.toContain(title);
    expect(wire).not.toContain(link);
    await page.goto("/#chats");
    await page.getByRole("button", { name: `Open conversation with ${sender}` }).first().click();
    const received = page.getByRole("log", { name: "Messages" }).getByRole("link", { name: `${title} preview.example.com` });
    await expect(received).toHaveAttribute("href", link);
    // Both apps are current, so the chat runs on the hybrid suite for every member and both
    // sides say so (core `post_quantum`; the classical state is covered by tests/post_quantum.rs)
    // in the chat start header (096ae6268).
    for (const side of [page, guest]) {
      const lock = side.locator('.chat-start-lock [data-encryption="post-quantum"]');
      await expect(lock).toBeVisible({ timeout: 30_000 });
      await expect(lock).toHaveText('Post-quantum end-to-end encrypted');
    }
    expect(outgoingPreviewRequests).toBe(1);
    expect(incomingPreviewRequests).toBe(0);
  } finally {
    await context.close();
  }
});
