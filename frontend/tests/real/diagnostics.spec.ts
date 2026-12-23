import { expect, test } from "@playwright/test";
import { openSettings } from "../settings";
import { opened } from "./backend";
import { proofCaptions } from "./proof";

test("review, receive and delete a real problem report", { tag: "@phone" }, async ({ page }, info) => {
  const withScreenshot = page.viewportSize()!.width === 390;
  await page.goto("/#people");
  await opened(page);
  const proofs = proofCaptions(info);
  proofs.begin();
  const menu = await openSettings(page);
  // Report a problem sits in the "Help and legal" card (docs/specs/settings-design.md).
  await expect(menu.locator('[data-settings-group="report-problem"]')).toBeVisible();
  await menu.getByRole("button", { name: "Report a problem" }).click();
  await menu.getByRole("textbox", { name: "Describe the problem" }).fill("Synthetic call connected without audio.");
  await page.evaluate(() => {
    localStorage.setItem("synthetic-contact-id", "synthetic-private-file-name");
    console.warn("synthetic-secret-message", { cookie: "synthetic-cookie" });
  });
  if (withScreenshot) {
    const image = await menu.screenshot();
    await menu.locator('input[type="file"]').setInputFiles({ name: "private-name.png", mimeType: "image/png", buffer: image });
    await expect(menu.getByRole("img", { name: "Screenshot (optional)" })).toBeVisible();
  }
  let requests = 0;
  page.on("request", (request) => { if (request.url().endsWith("/diagnostic-reports")) requests++; });
  await menu.getByRole("button", { name: "Review report" }).click();
  await expect(menu.getByText("Synthetic call connected without audio.", { exact: true })).toBeVisible();
  await expect(menu.getByRole("button", { name: "Close settings" })).toBeInViewport();
  await expect(menu.locator("pre")).toContainText("Console");
  await expect(menu.locator("pre")).not.toContainText("synthetic-");
  expect(requests).toBe(0);
  await page.screenshot({ path: info.outputPath("diagnostics-review.png") });
  proofs.endStep("Review the description and device logs before sending.");
  const submitted = page.waitForRequest((request) => request.url().endsWith("/diagnostic-reports") && request.method() === "POST");
  await menu.getByRole("button", { name: "Send report" }).click();
  const request = await submitted;
  const body = request.postDataJSON();
  expect(body.entries.flat().every((value: unknown) => typeof value === "number")).toBe(true);
  expect(request.headers().authorization).toBeUndefined();
  expect(body.screenshot !== null).toBe(withScreenshot);
  expect(JSON.stringify(body)).not.toContain("private-name.png");
  await expect(menu.getByRole("status")).toContainText(`Report received. Reference: ${body.id}`);
  await page.screenshot({ path: info.outputPath("diagnostics-received.png") });
  proofs.endStep("The server confirms receipt and returns a reference.");
  await openSettings(page, "Privacy");
  await menu.getByRole("button", { name: "Diagnostics" }).click();
  await menu.getByTestId("diagnostics-retention").click();
  await page.getByRole("dialog", { name: "Keep logs on this device" }).getByRole("radio", { name: "Off", exact: true }).click();
  await menu.getByRole("button", { name: "Delete logs" }).click();
  await expect(menu.getByText("Logs deleted.")).toBeVisible();
  await expect(menu.getByText("No recent logs.")).toBeVisible();
  await page.screenshot({ path: info.outputPath("diagnostics-privacy.png") });
  proofs.endStep("Turn local retention off and delete existing logs.");
  await proofs.save();
});
