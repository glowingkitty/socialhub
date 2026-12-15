import { expect } from "@playwright/test";
import { readFile } from "node:fs/promises";
import ts from "typescript";

async function samplePdf() {
  const source = await readFile(new URL("../../src/lib/components/ChatPdfViewer.preview.ts", import.meta.url), "utf8");
  const { outputText } = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ESNext } });
  const fixture = await import(`data:text/javascript;base64,${Buffer.from(outputText).toString("base64")}`);
  return fixture.samplePdf();
}

export async function openCachedShare(page, fields, pdf) {
  const id = await page.evaluate(async ({ fields, pdf }) => {
    const form = new FormData();
    for (const [name, value] of Object.entries(fields)) form.set(name, value);
    if (pdf) form.append("files", new File([pdf], "Workshop plan.pdf", { type: "application/pdf" }));
    const key = crypto.randomUUID();
    await (await caches.open("socialhub-share")).put(`/share-target/${key}`, new Response(form));
    return key;
  }, { fields, pdf });
  const url = new URL(page.url());
  url.pathname = "/";
  url.searchParams.set("share", id);
  url.hash = "chats";
  await page.goto(url.href);
  const sheet = page.getByRole("dialog", { name: "Share to SocialHub" });
  await expect(sheet).toBeVisible();
  return sheet;
}

export default async function (page, { caption, checkpoint }) {
  await page.addLocatorHandler(page.getByRole("dialog").getByRole("button", { name: "Not now", exact: true }), async (button) => {
    await button.click();
  }, { times: 1 });
  const source = "https://example.org/workshop.pdf";
  const sheet = await openCachedShare(page, { url: source }, await samplePdf());
  const preview = sheet.getByRole("region", { name: "1 item" });
  await expect(preview.locator("img")).toBeVisible();
  await expect(preview).toContainText("2 pages");
  await expect(preview).not.toContainText("example.org");
  await expect(sheet.getByRole("button", { name: "New event" })).toHaveCount(0);
  caption("The first page, filename, size and page count identify one shared PDF.");
  await checkpoint("pdf-preview");
  await page.waitForTimeout(1700);

  const first = sheet.getByRole("button", { name: /^Christopher, / });
  const second = sheet.locator("[data-chat-id]").filter({ hasNotText: "Christopher" }).first();
  const secondName = (await second.locator("strong").innerText()).trim();
  await first.click();
  await second.click();
  await expect(sheet.getByText("Sent separately to each – no group is created.")).toBeVisible();
  caption("Choose two recipients. Each chat gets its own message.");
  await checkpoint("two-recipients");
  await page.waitForTimeout(1600);
  await sheet.getByRole("button", { name: "Send to 2" }).click();
  await expect(sheet).toBeHidden();

  for (const [index, name] of ["Christopher", secondName].entries()) {
    if (index) {
      await page.getByRole("button", { name: "Back to chats", exact: true }).focus();
      await page.keyboard.press("Enter");
    }
    await page.getByRole("button", { name: `Open conversation with ${name}`, exact: false }).first().click();
    const log = page.getByRole("log", { name: "Messages" });
    const file = log.getByText("Workshop plan.pdf", { exact: true });
    await expect(file).toBeVisible();
    await expect(log).not.toContainText(source);
    await expect(log.getByRole("button", { name: /Download.*Workshop plan/ })).toHaveCount(0);
    await file.scrollIntoViewIfNeeded();
    caption(`${name} received the PDF. The source URL is absent.`);
    await checkpoint(`recipient-${index + 1}`);
    await page.waitForTimeout(1500);
  }

  caption("Share a web page to create an event.");
  const event = await openCachedShare(page, { title: "Winter makers meetup", text: "https://lu.ma/winter-makers" });
  await event.getByRole("button", { name: "New event" }).click();
  const composer = page.locator('[data-component="EventComposer"]');
  await expect(composer.getByRole("textbox", { name: "Event name" })).toHaveValue("Winter makers meetup");
  caption("New event opens the prefilled form in one tap.");
  await checkpoint("event-composer");
  await page.waitForTimeout(1500);

  const postShare = await openCachedShare(page, { url: source }, await samplePdf());
  await postShare.getByRole("button", { name: "New post", exact: true }).click();
  const post = page.getByRole("dialog", { name: "Create post" });
  await expect(post.getByRole("img", { name: "Photo preview", exact: true })).toBeVisible();
  await expect(post.locator("textarea")).toHaveValue("");
  caption("New post opens with the PDF attached and its caption ready to edit.");
  await checkpoint("post-composer");
  await page.waitForTimeout(1500);
}
