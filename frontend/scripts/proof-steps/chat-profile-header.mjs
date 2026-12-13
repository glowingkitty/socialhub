export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const header = page.locator(".chat-header").last();
  const person = header.getByRole("link", { name: "Christopher", exact: true });
  await person.waitFor();
  await header.getByRole("button", { name: "Chat info" }).waitFor();
  await header.getByRole("button", { name: "Call Christopher" }).waitFor();
  const prompt = page.getByRole("dialog", { name: "Get notified when Christopher replies" });
  if (await prompt.waitFor({ timeout: 2500 }).then(() => true, () => false)) {
    await prompt.getByRole("button", { name: "Not now", exact: true }).click();
    await prompt.waitFor({ state: "hidden" });
  }

  caption("The chat header shows Christopher’s photo and name.");
  await checkpoint?.("chat-profile-header");
  await person.locator("img").click();

  const profile = page.getByRole("region", { name: "Profile details" });
  await profile.getByRole("button", { name: /You met at xHain Hack & Makespace/ }).waitFor();
  caption("Tap the photo to open Christopher’s profile and see where you met.");
  await checkpoint?.("chat-header-profile");
}
