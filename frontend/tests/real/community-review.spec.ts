import { expect, test } from "@playwright/test";
import { account, signUp } from "./backend";
import { proofCaptions } from "./proof";

test("the owner changes moderation and acknowledges cloud review before a checked send @phone", async ({ page }, info) => {
  const title = "Community review workshop";
  const captions = proofCaptions(info);
  await signUp(page, account("communityreview"));
  await page.goto("/#chats");
  await page.getByRole("button", { name: "Start a new chat" }).click();
  await page.getByRole("button", { name: "New community", exact: true }).click();
  await page.getByLabel("Community name").fill(title);
  await page.getByRole("button", { name: "Create community" }).click();
  const community = page.getByRole("dialog", { name: title });
  const settings = community.getByRole("group", { name: "Content moderation" });
  await expect(settings.getByRole("radio", { name: "On-device only" })).toBeChecked();
  captions.begin();
  await settings.getByRole("radio", { name: "Off", exact: true }).check();
  await expect(settings.getByRole("status")).toContainText("Harmful media");
  await settings.getByRole("button", { name: "Save" }).click();
  await expect(community.getByRole("status").first()).toContainText("Automatic community checks are off");
  captions.endStep("On-device review is the default. Turning it off shows a warning.");
  await settings.getByRole("radio", { name: "Cloud review" }).check();
  await settings.getByRole("radio", { name: "Images and text posts" }).check();
  await settings.getByRole("textbox", { name: "Rules for cloud review" }).fill("Only post about repairing items.");
  await settings.getByRole("checkbox", { name: "I understand and accept cloud review" }).check();
  await settings.getByRole("button", { name: "Save" }).click();
  await expect(community.getByRole("button", { name: "I understand and accept cloud review" })).toBeVisible();
  await page.screenshot({ path: info.outputPath("cloud-review-settings.png") });
  captions.endStep("Cloud review explains who can read the selected content.");
  await community.getByRole("button", { name: "I understand and accept cloud review" }).click();
  await expect(community.getByRole("button", { name: "I understand and accept cloud review" })).toHaveCount(0);
  await community.getByRole("button", { name: "General", exact: true }).click();
  await expect(page.getByRole("status").filter({ hasText: "no longer fully end-to-end private" })).toBeVisible();
  await expect(page.locator(".device-note [data-encryption]")).toHaveCount(0);
  await page.getByRole("textbox", { name: "Message", exact: true }).fill("The workbench is available.");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await expect(page.getByRole("log", { name: "Messages" }).getByText("The workbench is available.")).toBeVisible();
  await expect(page.getByRole("log", { name: "Messages" }).getByText("Sent", { exact: true })).toBeVisible();
  await page.screenshot({ path: info.outputPath("cloud-review-channel.png") });
  captions.endStep("The channel keeps the cloud notice visible while members chat.");
  const image = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement("canvas"), { width: 320, height: 320 });
    const context = canvas.getContext("2d")!;
    context.fillStyle = "#f4e4d6";
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.fillStyle = "#a74931";
    context.fillRect(80, 80, 160, 160);
    return canvas.toDataURL("image/jpeg").split(",")[1];
  });
  await page.getByLabel("Choose an attachment").setInputFiles({
    name: "workbench-sketch.jpg", mimeType: "image/jpeg", buffer: Buffer.from(image, "base64"),
  });
  const composer = page.getByRole("dialog", { name: /^Send to / });
  await composer.getByRole("textbox", { name: "Caption" }).fill("A sketch of the repair.");
  await composer.getByRole("button", { name: "Send", exact: true }).click();
  const imageMessage = page.getByRole("log", { name: "Messages" }).locator(".chat-message-row")
    .filter({ hasText: "A sketch of the repair." });
  await expect(imageMessage.locator(".cm-grid")).toBeVisible();
  await expect(imageMessage.getByText("Sent", { exact: true })).toBeVisible({ timeout: 60000 });
  await page.screenshot({ path: info.outputPath("cloud-review-image.png") });
  captions.endStep("An uploaded sketch passes the isolated cloud check before the chat confirms the send.");
  await captions.save();
});
