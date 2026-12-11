import { expect } from "@playwright/test";
import { generatedPostPhoto } from "./posts-discovery.mjs";

export default async function (page, { caption, checkpoint }) {
  const url = new URL("/dev/preview/ContactForm?chrome=0&variant=monthAndYear", page.url());
  await page.goto(url.href);
  await expect(page.getByLabel("Year", { exact: true })).toHaveValue("2024");
  await expect(page.getByRole("combobox", { name: "Month", exact: true })).toHaveValue("06");
  await page.getByLabel("Year", { exact: true }).scrollIntoViewIfNeeded();
  caption("A meeting date can have a month and year, or only a year.");
  await checkpoint("month-and-year");
  await page.getByRole("combobox", { name: "When you met", exact: true }).selectOption("year");
  await expect(page.getByRole("combobox", { name: "Month", exact: true })).toHaveCount(0);
  await expect(page.getByRole("textbox", { name: "Home address" })).toBeVisible();
  await checkpoint("year-only");

  await page.getByLabel("Take or choose a photo of you two").setInputFiles(await generatedPostPhoto(page));
  await expect(page.getByRole("group", { name: "Crop contact photo", exact: true })).toBeVisible();
  caption("The contact form uses the same square crop editor.");
  await page.getByRole("button", { name: "Use this photo" }).click();
  const photo = page.getByRole("img", { name: "Contact photo", exact: true });
  await expect(photo).toBeVisible();
  await photo.evaluate((image) => image.scrollIntoView({ block: "center" }));
}
