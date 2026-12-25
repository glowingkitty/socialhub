import { expect, test } from "@playwright/test";
import { relation } from "../list-filter";
import { syntheticProfile } from "../../scripts/proof-steps/profile-screenshot-fixture";

test("reads and crops a synthetic profile locally and saves it without a meeting", async ({ page, context }) => {
  const screenshot = await syntheticProfile(context);
  const externalRequests: string[] = [];
  await page.goto("/#people");
  await page.waitForLoadState("networkidle");
  context.on("request", (request) => {
    const url = new URL(request.url());
    if (url.protocol.startsWith("http") && (url.origin !== new URL(page.url()).origin || request.method() !== "GET")) {
      externalRequests.push(request.url());
    }
  });
  await page.getByRole("button", { name: "Add contact", exact: true }).click();
  await page.getByRole("link", { name: "Import instead", exact: true }).click();
  await page.getByRole("button", { name: "Profile screenshot", exact: true }).click();
  const flow = page.locator(".screenshot-import");
  await flow.locator('input[type="file"]').setInputFiles({ name: "profile.png", mimeType: "image/png", buffer: screenshot });
  await expect(flow.getByRole("textbox", { name: "Username" })).toHaveValue("juniper.vale", { timeout: 25000 });
  await expect(flow.getByRole("textbox", { name: "Name", exact: true })).toHaveValue("Juniper Vale");
  await flow.getByText("Profile photo", { exact: true }).click();
  await flow.getByRole("button", { name: "Select photo crop" }).press("Enter");
  await expect(flow.getByRole("checkbox", { name: "Keep the cropped photo" })).toBeChecked();
  await flow.getByRole("button", { name: "Add contact", exact: true }).click();
  await expect(flow.getByRole("status")).toHaveText("Contact added.");
  const saved = await page.evaluate(() => JSON.parse((globalThis as any).__shStored("socialhub-ui-demo-v1")!).contacts[0]);
  expect(saved).toMatchObject({
    name: "Juniper Vale",
    meetingPlace: null,
    importSource: "screenshot",
    photoId: expect.any(String),
    accounts: [expect.objectContaining({ handle: "juniper.vale" })],
  });
  expect(externalRequests).toEqual([]);

  await flow.getByRole("button", { name: "Done" }).click();
  await page.getByRole("button", { name: "Back to people" }).click();
  await expect(page.getByRole("button", { name: "View Juniper Vale's profile" })).toBeVisible();
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  await relation(page, "Met").or(relation(page, "Connected")).first().click();
  await expect(page.getByRole("button", { name: "View Juniper Vale's profile" })).toHaveCount(0);
});
