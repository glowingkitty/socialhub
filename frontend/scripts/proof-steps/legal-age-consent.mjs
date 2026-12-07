// Proof: minimum age 16 in the consent checkbox (owner decision 7 Dec 2026), the terms saying so,
// and a decided appeal that shows when a person decided it (never who). The fixture demo already
// has a profile, so the consent sheet is shown in its component preview (the live app shows the
// same LocalProfileForm before the first key is made).
//   node frontend/scripts/proof-capture.mjs --name legal-age-consent --hash people \
//     --steps frontend/scripts/proof-steps/legal-age-consent.mjs
const pause = (page, ms = 900) => page.waitForTimeout(ms);

export default async function steps(page, { width, caption, checkpoint }) {
  const origin = new URL(page.url()).origin;
  const preview = (component, variant = "") =>
    page.goto(`${origin}/dev/preview/${component}?chrome=0&palette=terracotta&width=${width}${variant ? `&variant=${variant}` : ""}`);
  await preview("LocalProfileForm");
  const form = page.locator("form.local-profile-form");
  await form.waitFor();
  caption("The guest sheet: a name and one checkbox. It now confirms the minimum age of 16.");
  const name = form.getByRole("textbox", { name: "Your name" });
  await name.fill("");
  await name.pressSequentially("Mika", { delay: 40 });
  const box = form.getByRole("checkbox", { name: /I’m 16 or older and accept the Terms of Use and the Privacy Policy/ });
  await box.waitFor();
  await pause(page);
  await checkpoint("consent-sheet");
  caption("No birth date and no extra step: Continue needs only the checkbox.");
  await form.getByRole("button", { name: "Continue" }).click();
  await pause(page);
  await checkpoint("consent-required");
  caption("The Terms of Use say it plainly: you must be 16 or older.");
  await form.getByRole("link", { name: "Terms of Use" }).click();
  const terms = page.getByRole("dialog", { name: "Terms of Use" });
  const age = terms.getByText("You must be 16 or older to use SocialHub.", { exact: false });
  await age.scrollIntoViewIfNeeded();
  await pause(page, 1500);
  await checkpoint("terms-minimum-age");
  await terms.getByRole("button", { name: "Close Terms of Use" }).click();
  await box.check();
  await pause(page, 700);
  await checkpoint("consent-checked");

  caption("A decided appeal shows that a person decided it, and when. Never who.");
  await preview("StatementOfReasons", "appealDecided");
  await page.getByText("A person reviewed your appeal on 7 December 2026 and kept the decision.").waitFor();
  await pause(page, 1500);
  await checkpoint("appeal-decided");
}
