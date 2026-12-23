import { execFileSync } from "node:child_process";
import { expect, test } from "@playwright/test";
import { account, signUp } from "./backend";
import { proofCaptions } from "./proof";
import { API_URL } from "../../playwright.real.config";

test("the web composer schedules and edits a public post for server release while closed", async ({ page, context }, info) => {
  test.skip(process.env.SOCIALHUB_E2B_CALL_BUDGET !== "1", "Requires the isolated database and worker");
  const captions = proofCaptions(info);
  const a = account("postqueue");
  await signUp(page, a);
  captions.begin();
  await page.goto("/#posts");
  await page.getByRole("button", { name: "Create post", exact: true }).click();
  const composer = page.getByRole("form", { name: "Create a post" });
  const body = "The community garden opens tomorrow at eleven.";
  await composer.getByRole("textbox", { name: "Your post" }).fill(body);
  await composer.getByRole("button", { name: /^Audience:/ }).click();
  await composer.getByRole("button", { name: "Everyone", exact: true }).click();
  await composer.getByRole("button", { name: "Post", exact: true }).hover();
  await page.mouse.down();
  const dialog = page.getByRole("dialog", { name: "Schedule post", exact: true });
  await expect(dialog.getByLabel("Date and time")).toBeVisible();
  await page.mouse.up();
  const request = page.waitForResponse((response) =>
    response.url() === API_URL + "/posts" && response.request().method() === "POST",
  );
  await dialog.getByRole("button", { name: "Schedule", exact: true }).click();
  const result = await (await request).json();
  expect(result.status).toBe("scheduled");
  // Scheduled: the sheets close with a notice of when it goes out; the list is under + (owner, build 14).
  await expect(page.getByText(/^Scheduled for /)).toBeVisible();
  const composerTools = page.getByRole("form", { name: "Create a post" }).getByRole("group", { name: "Post attachments and audience" });
  await composerTools.locator(".composer-action-toggle").click();
  await composerTools.getByRole("button", { name: "Scheduled posts" }).click();
  const list = page.getByRole("dialog", { name: "Scheduled posts" });
  await expect(list.getByText(body)).toBeVisible();
  captions.endStep("The server has approved the post and the composer shows its scheduled publication time.");
  await page.screenshot({ path: info.outputPath("scheduled-post.png") });

  const editedBody = "The community garden opens tomorrow at noon.";
  await list.getByRole("button", { name: "Edit schedule" }).click();
  const editor = page.getByRole("dialog", { name: "Edit schedule", exact: true });
  await editor.getByLabel("Post text").fill(editedBody);
  const due = new Date(Date.now() + 2 * 60 * 60_000);
  const local = new Date(due.getTime() - due.getTimezoneOffset() * 60_000);
  await editor.getByLabel("Date and time").fill(local.toISOString().slice(0, 16));
  await editor.getByRole("button", { name: "Save", exact: true }).click();
  await expect(list.getByText(editedBody)).toBeVisible();
  captions.endStep("The edited text and new publication time appear in the schedule list.");
  await page.screenshot({ path: info.outputPath("edited-post.png") });

  expect(result.id).toMatch(/^[a-f0-9-]{36}$/);
  await captions.save();
  await page.close();

  const sql = (statement: string) => execFileSync("psql", [
    "-h", "127.0.0.1", "-p", "5457", "-U", "socialhub", "-d", "socialhub",
    "-v", "ON_ERROR_STOP=1", "-tA", "-c", statement,
  ], { env: { ...process.env, PGPASSWORD: "development-only-socialhub" } }).toString().trim();
  sql(`UPDATE posts SET scheduled_at=now()-interval '2 seconds' WHERE id='${result.id}'`);
  await expect.poll(() => sql(`SELECT status FROM posts WHERE id='${result.id}'`), { timeout: 30_000 }).toBe("published");
  const reopened = await context.newPage();
  await reopened.goto("/#posts");
  await expect(reopened.locator("article").filter({ hasText: editedBody }).first()).toBeVisible({ timeout: 30_000 });
  await reopened.screenshot({ path: info.outputPath("released-post.png") });
});
