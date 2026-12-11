export default async function steps(page, { caption, checkpoint }) {
  const description = page.getByRole("textbox", { name: "Describe the problem" });
  await description.waitFor();
  await checkpoint("report");
  caption("Describe the problem and choose whether to attach a screenshot.");
  await description.pressSequentially("Synthetic call connected without audio.");
  await page.getByRole("button", { name: "Review report" }).click();
  await page.getByRole("button", { name: "Send report" }).waitFor();
  caption("Review what the report includes before sending.");
  await checkpoint("review");
}
