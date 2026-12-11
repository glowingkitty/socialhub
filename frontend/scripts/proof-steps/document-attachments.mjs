import { samplePdf } from "../../src/lib/components/ChatPdfViewer.preview.ts";

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await page.getByLabel("Choose an attachment").setInputFiles([
    { name: "Workshop plan.pdf", mimeType: "application/pdf", buffer: Buffer.from(samplePdf()) },
  ]);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  try {
    await log.locator(".cf-document-thumb").waitFor({ timeout: 12_000 });
  } catch (error) {
    await checkpoint("preview-unavailable");
    console.error(await log.innerText());
    throw error;
  }
  caption("The attachment shows a first-page preview and the page count.");
  await page.waitForTimeout(1400);
  await checkpoint("file-card");
  await log.getByRole("button", { name: /^Open Workshop plan\.pdf/ }).click();
  await page.getByRole("img", { name: "Workshop plan.pdf, page 1" }).waitFor();
  caption("The PDF opens in SocialHub, with Download still available.");
  await page.waitForTimeout(1700);
  await checkpoint("pdf-page-one");
  await page.getByRole("button", { name: "Next page" }).click();
  await page.getByRole("img", { name: "Workshop plan.pdf, page 2" }).waitFor();
  caption("Next page renders the second page.");
  await page.waitForTimeout(1600);
}
