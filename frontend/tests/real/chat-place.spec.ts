import { expect, test } from "@playwright/test";
import { mockPlaces } from "../contact-helpers";
import { acceptProfileSheet, account, guestName, signUp } from "./backend";

test("the selected place reaches the other device without plaintext or map requests", async ({ page, browser }) => {
  const owner = account("placeowner");
  const sender = guestName("placeguest");
  const context = await browser.newContext();
  try {
    const guest = await context.newPage();
    await mockPlaces(guest);
    await signUp(page, owner);
    await page.evaluate(() => Object.defineProperty(navigator.clipboard, "writeText", {
      value: async (value: string) => { document.documentElement.dataset.lastCopied = value; },
    }));
    await page.getByRole("button", { name: "Share your profile" }).first().click();
    await page.getByRole("button", { name: "Copy connection link" }).click();
    const invitation = await page.locator("html").getAttribute("data-last-copied");
    expect(invitation).toMatch(/\/connect#c=v[12]\./); // v2: made on the device (docs/specs/offline-qr.md)
    await guest.goto(invitation!);
    await acceptProfileSheet(guest, sender);
    await guest.getByRole("dialog", { name: "Where did you meet?" }).getByRole("button", { name: "Skip", exact: true }).click();
    await guest.getByRole("region", { name: "Profile details" }).getByRole("button", { name: "Message", exact: true }).click();

    await guest.locator(".composer-action-toggle").click();
    await guest.getByRole("button", { name: "Share a place", exact: true }).click();
    const picker = guest.getByRole("dialog", { name: "Share a place", exact: true });
    await picker.getByRole("textbox").fill("Drawing Room");
    await picker.getByRole("button", { name: /^Drawing Room Café/ }).click();
    const written = guest.waitForRequest((request) =>
      request.method() === "POST" && /\/chats\/[^/]+\/messages$/.test(request.url()));
    await picker.getByRole("button", { name: "Share", exact: true }).click();
    const wire = (await written).postData()!;
    for (const secret of ["Drawing Room", "Oranienstraße", "10997", "13.42", "node/42"]) {
      expect(wire).not.toContain(secret);
    }

    const requests: string[] = [];
    await page.route(/tile\.openstreetmap|photon\.komoot|overpass-api|maps\.apple|google\.com\/maps/, (route) => {
      requests.push(route.request().url());
      return route.abort();
    });
    await page.goto("/#chats");
    await page.getByRole("button", { name: `Open conversation with ${sender}` }).first().click();
    const card = page.getByRole("log", { name: "Messages" }).locator(".chat-place-card").last();
    await expect(card).toContainText("Drawing Room Café");
    await expect(card).toContainText("cafe");
    await expect(card).toContainText("Oranienstraße 7");
    await expect(card).toContainText("10997 Berlin");
    await expect(card.getByRole("link", { name: "Google Maps" })).toHaveAttribute("href", /query=52\.5%2C13\.42/);
    expect(requests).toEqual([]);

    const legacy = "Old garden\nhttps://www.openstreetmap.org/?mlat=52.48&mlon=13.45";
    await guest.getByRole("textbox", { name: "Message", exact: true }).fill(legacy);
    await guest.getByRole("button", { name: "Send", exact: true }).click();
    const old = page.locator(".chat-place-card").filter({ hasText: "Old garden" });
    await expect(old.getByRole("link", { name: "Google Maps" })).toHaveAttribute("href", /query=52\.48%2C13\.45/);
    expect(requests).toEqual([]);
  } finally {
    await context.close();
  }
});
