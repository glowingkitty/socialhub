// Proof steps for Marco's 28 Nov connect flow (used by proof-capture.mjs): the plus opens the
// scanner (no photo or show-QR buttons, one back button), the sheet drag moves scanner and form
// together both ways (the circle travels into the form header), a SocialHub search result
// continues in the prefilled contact form, and About me shows messenger circles and rows.
const pause = (page, ms) => page.waitForTimeout(ms);

async function slowDrag(page, from, to, steps = 40) {
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  for (let i = 1; i <= steps; i++) {
    await page.mouse.move(from.x + ((to.x - from.x) * i) / steps, from.y + ((to.y - from.y) * i) / steps);
    await pause(page, 24);
  }
}

export default async function steps(page, { device, width, height, caption, checkpoint }) {
  await page.getByRole("button", { name: "Add contact", exact: true }).click();
  await page.getByRole("menuitem", { name: "Add contact", exact: true }).click();
  await page.getByRole("button", { name: "Add a contact manually" }).waitFor();
  caption("The plus opens the scanner: one back button, no photo or QR buttons");
  await pause(page, 1400);
  await checkpoint?.("scanner");
  if (device === "phone") {
    const sheet = (await page.getByRole("button", { name: "Add a contact manually" }).boundingBox());
    const x = sheet.x + sheet.width / 2;
    const y = sheet.y + 24;
    caption("Swiping up moves both views with the finger; the circle travels into the header");
    await slowDrag(page, { x, y }, { x, y: y - height * 0.32 }, 30);
    await pause(page, 500);
    await checkpoint?.("halfway");
    await slowDrag(page, { x, y: y - height * 0.32 }, { x, y: y - height * 0.08 }, 20).catch(() => undefined);
    caption("Back down: everything reverses");
    await pause(page, 400);
    await page.mouse.move(x, y - height * 0.6, { steps: 25 });
    await page.mouse.up();
    await pause(page, 900);
    await checkpoint?.("form");
    const pull = await page.locator(".form-pull").boundingBox();
    caption("Swipe down from the top: back to the scanner");
    await slowDrag(page, { x: pull.x + pull.width / 2, y: pull.y + 30 }, { x: pull.x + pull.width / 2, y: pull.y + height * 0.55 }, 30);
    await page.mouse.up();
    await pause(page, 900);
  }
  caption("A SocialHub person found by search continues in the same contact form, prefilled");
  const search = page.getByRole("textbox", { name: "Search SocialHub username" });
  await search.click();
  await search.pressSequentially("marco", { delay: 60 });
  await page.locator(".results").getByRole("button", { name: /Marco/ }).click();
  await page.getByRole("button", { name: "Save and send request" }).waitFor();
  await pause(page, 1600);
  await checkpoint?.("prefilled");

  await page.goto(new URL("/people?person=lena", page.url()).href);
  const pane = page.locator(".context-pane");
  await pane.getByRole("tab", { name: "About me", exact: true }).click();
  const circles = pane.getByRole("region", { name: "Ways to reach Lena" });
  await circles.scrollIntoViewIfNeeded();
  caption("About me: messenger circles; tap one to open it, plus to add your own (locked)");
  await pause(page, 1000);
  await circles.getByRole("button", { name: "Add a way to reach Lena" }).click();
  await circles.getByRole("combobox", { name: "Type" }).selectOption("whatsapp");
  await circles.getByRole("textbox", { name: "WhatsApp" }).pressSequentially("+49 151 5550102", { delay: 40 });
  await circles.getByRole("button", { name: "Save", exact: true }).click();
  await pause(page, 1200);
  await circles.scrollIntoViewIfNeeded();
  await checkpoint?.("about");
  if (width >= 900) await pause(page, 300);
}
