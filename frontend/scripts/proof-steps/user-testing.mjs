import { expect } from "@playwright/test";
import { generatedPostPhoto } from "./posts-discovery.mjs";

export default async function (page, { checkpoint, caption, device }) {
  const people = page.locator(".people-grid .profile-card").first();
  await expect(people).toBeVisible();
  await people.scrollIntoViewIfNeeded();
  const box = await people.boundingBox();
  const regular = box.width;
  const x = box.x + box.width / 2;
  const y = box.y + box.height / 2;
  caption("Pinch inward to see twice as many profiles per row.");
  if (device === "phone") {
    const input = await page.context().newCDPSession(page);
    const points = (distance) => [{ x: x - distance, y, id: 1 }, { x: x + distance, y, id: 2 }];
    await input.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(48) });
    await input.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(20) });
    await input.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await input.detach();
  } else {
    await page.mouse.move(x, y);
    await page.keyboard.down("Control");
    await page.mouse.wheel(0, 60);
    await page.keyboard.up("Control");
  }
  await expect(page.locator(".people-overview")).toHaveAttribute("data-people-density", "compact");
  const compact = (await people.boundingBox()).width;
  expect(compact / regular).toBeCloseTo(.5, 1);
  await people.scrollIntoViewIfNeeded();
  await expect(people).toBeInViewport();
  await checkpoint("people-compact");

  await page.goto(new URL("/people?person=marco", page.url()).href);
  await page.getByRole("tab", { name: "About me", exact: true }).click();
  const panel = page.getByRole("region", { name: "Profile details" });
  const block = panel.getByRole("button", { name: "Block", exact: true });
  await block.scrollIntoViewIfNeeded();
  await expect(block).toBeVisible();
  await expect(panel.getByRole("button", { name: "Report", exact: true })).toBeVisible();
  caption("Block and Report sit at the end of About me.");
  await checkpoint("profile-about");

  await page.goto(new URL("/#add_contact", page.url()).href);
  await page.getByRole("button", { name: "Add a contact manually" }).click();
  const form = page.getByRole("region", { name: "Enter a contact" });
  await form.getByLabel("Name", { exact: true }).fill("Robin Lee");
  await form.getByRole("button", { name: "Save contact" }).click();
  const details = page.getByRole("region", { name: "Contact details" });
  await expect(details.getByRole("heading", { name: "Robin Lee" })).toBeVisible();
  const opened = page.waitForEvent("filechooser");
  await details.getByRole("button", { name: "Change profile pictures" }).click();
  await (await opened).setFiles(await generatedPostPhoto(page));
  const editor = page.getByRole("group", { name: "Crop contact photo", exact: true });
  await expect(editor).toBeVisible();
  const zoom = page.getByRole("slider", { name: "Crop contact photo zoom" });
  await zoom.fill("150");
  caption("Tap the initials to choose a photo, then adjust the crop.");
  await checkpoint("contact-crop");
  await page.getByRole("button", { name: "Use this photo" }).click();
  await expect(details.getByRole("img", { name: "Photo of Robin Lee" })).toHaveAttribute("src", /^blob:/);
  await checkpoint("contact-photo");

  await page.goto(new URL("/#chats", page.url()).href);
  await page.getByRole("button", { name: /^Open conversation with Friday Makers/ }).first().click();
  await page.getByRole("textbox", { name: "Message", exact: true }).fill("See you at the workshop!");
  caption("The message scales up slightly as it appears.");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await expect(page.getByRole("log", { name: "Messages" }).getByText("See you at the workshop!", { exact: true })).toBeVisible();
}
