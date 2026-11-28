// Proof steps for optional profile verification (used by proof-capture.mjs, start with
// --hash people): the "Verify your profile" card on the own profile, consent, the camera check with
// a synthetic person (a drawn head; no real face) following the random prompts, the result, the
// badge next to the name and the settings menu entry. Demo build: the face match itself is
// covered by tests (crates/socialhub-face, tests/real/verification.spec.ts).
import { followPrompts, installSyntheticFace } from "../../tests/verification-helpers.ts";

export default async function steps(page, { caption, checkpoint }) {
  await installSyntheticFace(page);
  await page.goto(new URL("/profile", page.url()).href);
  await page.getByRole("heading", { level: 1 }).waitFor();
  await page.waitForTimeout(900);
  caption("Own profile: a gentle “Verify your profile” card");
  await checkpoint("card");
  await page.getByRole("region", { name: "Verify your profile" }).getByRole("button", { name: "Verify" }).click();
  await page.waitForTimeout(900);
  caption("Consent first: what runs on this device and what is never stored");
  await checkpoint("consent");
  const flow = page.locator(".verify-flow");
  await flow.getByRole("checkbox").check();
  await page.waitForTimeout(500);
  await flow.getByRole("button", { name: "Start camera" }).click();
  caption("Move your head around, then follow the random prompts");
  // Screenshot the first prompt while it is on screen.
  const shot = (async () => {
    await page.locator(".verify-arrow").waitFor({ timeout: 20_000 });
    await checkpoint("prompt");
  })();
  await followPrompts(page);
  await shot.catch(() => {});
  await flow.getByRole("heading", { name: "Your profile is verified" }).waitFor({ timeout: 20_000 });
  caption("Verified: valid until the private photo changes or for 12 months");
  await page.waitForTimeout(1200);
  await checkpoint("verified");
  await flow.getByRole("button", { name: "Done" }).click();
  await page.waitForTimeout(800);
  caption("The badge next to the name");
  await checkpoint("badge");
  await page.goto(new URL("/people", page.url()).href);
  await page.waitForTimeout(900);
  await page.locator("button[aria-label=\"Open menu\"]:visible,button[aria-label=\"Open settings\"]:visible").first().click();
  await page.waitForTimeout(800);
  caption("Settings menu: status, remove or verify again");
  await checkpoint("menu");
  await page.getByRole("button", { name: /Profile verified/ }).click();
  await page.waitForTimeout(1200);
}
