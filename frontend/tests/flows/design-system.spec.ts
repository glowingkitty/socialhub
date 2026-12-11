import { expect, test } from "@playwright/test";

test("design edits are scoped, copyable and clear on reload", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  const mutations: string[] = [];
  page.on("request", (request) => { if (!["GET", "HEAD"].includes(request.method())) mutations.push(request.method()); });
  await page.goto("/design");
  await expect(page.locator('meta[name="robots"]')).toHaveAttribute("content", /noindex/);
  const surface = page.locator(".design-catalog");
  await page.getByRole("button", { name: "Edit locally" }).click();
  await page.getByLabel("Token", { exact: true }).selectOption("accent");
  const input = page.getByLabel("New CSS value");
  await input.fill("not a colour");
  await page.getByRole("button", { name: "Apply preview" }).click();
  await expect(page.getByRole("alert")).toHaveText("Enter a valid CSS value for this token.");
  await input.fill("#345678");
  await page.getByRole("button", { name: "Apply preview" }).click();
  await expect(surface.getByRole("button", { name: "Apply preview" })).toHaveCSS("background-color", "rgb(52, 86, 120)");
  await page.getByLabel("Appearance").selectOption("dark");
  await expect(surface.getByRole("button", { name: "Apply preview" })).toHaveCSS("background-color", "rgb(246, 177, 142)");
  await page.getByLabel("Group").selectOption("components");
  await page.getByLabel("Token", { exact: true }).selectOption("button-padding-inline");
  await input.fill("26px");
  await page.getByRole("button", { name: "Apply preview" }).click();
  await expect(surface.getByRole("button", { name: "Apply preview" })).toHaveCSS("padding-left", "26px");
  await expect(page.getByLabel("Change list")).toHaveValue(/Terracotta, light.*--accent from "#ae5136" to "#345678"[\s\S]*PrimaryPill.*from "19px" to "26px"/);
  await page.getByRole("button", { name: "Copy changes" }).click();
  const changes = await page.evaluate(() => navigator.clipboard.readText());
  expect(changes).toContain("--button-padding-inline");
  await page.reload();
  await expect(page.getByRole("button", { name: "Edit locally" })).toHaveCSS("background-color", "rgb(174, 81, 54)");
  await expect(page.getByRole("button", { name: "Edit locally" })).toHaveCSS("padding-left", "19px");
  expect(mutations).toEqual([]);
});

test("sample report sheet shows inline errors and restores focus", async ({ page }) => {
  await page.goto("/design?theme=dark");
  const opener = page.getByRole("button", { name: "Try report error" });
  await opener.click();
  const sheet = page.getByRole("dialog", { name: "Report post" });
  await expect(sheet.getByRole("button", { name: "Close" })).toBeFocused();
  await sheet.getByRole("button", { name: "Harassment" }).click();
  await expect(sheet.getByRole("status")).toHaveText("Checking…");
  await expect(sheet.getByRole("alert")).toHaveText("Couldn’t send the report. Try again.");
  await page.keyboard.press("Escape");
  await expect(sheet).toHaveCount(0);
  await expect(opener).toBeFocused();
});
