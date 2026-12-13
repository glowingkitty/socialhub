import { readFile } from "node:fs/promises";
import { documentFiles } from "../../tests/fixtures/document-attachments.mjs";

export default async function steps(page, { caption, checkpoint }) {
  const create = page.getByRole("button", { name: "Create post", exact: true });
  if (await create.isVisible()) await create.click();
  const composer = page.getByRole("form", { name: "Create a post" });
  await composer.locator("input[data-post-attachment]").setInputFiles(documentFiles[0]);
  await composer.getByAltText("Photo preview").waitFor();
  await composer.getByRole("textbox").fill("Workshop files");
  caption("The sender creates an image preview before posting.");
  await page.waitForTimeout(1000);
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const latest = page.locator("[data-pinned-post]");
  await latest.getByText("Workshop files").waitFor();
  await latest.locator("[data-latest-thumb]").click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen post media" });
  await viewer.getByText("Workshop plan.pdf", { exact: true }).waitFor();
  caption("The post opens an image. Download document saves the PDF.");
  await checkpoint("post-document-viewer");
  const pending = page.waitForEvent("download");
  await viewer.getByRole("button", { name: "Download document" }).click();
  const saved = await pending;
  if (!/^Workshop[ _]plan\.pdf$/.test(saved.suggestedFilename())) throw new Error(`Unexpected PDF filename: ${saved.suggestedFilename()}`);
  const bytes = await readFile(await saved.path());
  if (!bytes.equals(documentFiles[0].buffer)) throw new Error("The downloaded file differs from the original PDF");
  await page.waitForTimeout(1000);
}
