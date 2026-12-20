// Routine photo question (owner, 19 Dec 2026): who and why, the explainer, Learn more, three answers.
export default async function record(page, { caption, checkpoint }) {
  await page.getByText("Just a routine check, nothing's wrong.", { exact: false }).first().waitFor({ state: "visible" });
  caption("A routine, random check: who you met, where, and why you're asked.");
  await checkpoint("question");
  await page.waitForTimeout(1400);
  await page.getByRole("link", { name: "Learn more" }).or(page.getByRole("button", { name: "Learn more" })).first().hover();
  caption("Learn more opens the privacy policy section on profile photo checks.");
  await page.waitForTimeout(1200);
  await page.getByRole("button", { name: "Not sure", exact: true }).hover();
  caption("Three clear answers: Yes, looks like them / No / Not sure.");
  await checkpoint("answers");
  await page.getByRole("button", { name: "Not sure", exact: true }).click();
  await page.waitForTimeout(1200);
  caption("Answered: it stays private.");
  await checkpoint("answered");
}
