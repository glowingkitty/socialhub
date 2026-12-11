export default async function record(page, { caption, checkpoint }) {
  const prompt = page.getByText("Does this photo look like them?", { exact: true });
  await prompt.waitFor({ state: "visible" });
  caption("The private question offers Yes and No.");
  await checkpoint("question");
  await page.waitForTimeout(1400);
  await page.getByRole("button", { name: "Yes", exact: true }).click();
  await prompt.waitFor({ state: "detached" });
  caption("The question disappears after the answer is accepted.");
  const owner = new URL(page.url());
  owner.searchParams.set("variant", "owner-not-confirmed");
  await page.goto(owner.href);
  await page.getByRole("button", { name: "Update photo" }).waitFor({ state: "visible" });
  caption("The owner sees the photo status and can update the picture.");
  await checkpoint("owner");
}
