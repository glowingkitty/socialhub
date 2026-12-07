// Proof steps for the link fixes of 6 Dec 2026 (docs/specs/invite-links.md,
// docs/specs/group-invite-links.md): a contact invite link carries no name, so the sheet says
// only "You're invited"; a new group invite link works for 30 days by default, "Never" stays.
const pause = (page, ms) => page.waitForTimeout(ms);
const TOKEN = "Rk4v9TzQ1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1Oo3PrX";
const FINGERPRINT = "3f".repeat(32);

export default async function steps(page, { caption, checkpoint }) {
  caption("A contact invite link: no name in it, the sheet names nobody");
  await page.goto(new URL(`/i/${TOKEN}#f=${FINGERPRINT}&a=1`, page.url()).href);
  const sheet = page.getByRole("dialog", { name: /You’re invited to SocialHub/ });
  await sheet.waitFor();
  await pause(page, 2200);
  await checkpoint?.("invite-no-name");
  await sheet.getByRole("button", { name: "Close invite" }).click();
  await pause(page, 700);

  caption("A new group's invite link works for 30 days by default");
  const chats = new URL(page.url());
  chats.hash = "chats";
  await page.goto(chats.href);
  await page.getByRole("button", { name: "Start a new chat" }).click();
  await page.getByRole("dialog", { name: "Say hello to someone" }).getByRole("button", { name: /New group/ }).click();
  const dialog = page.getByRole("dialog", { name: "New group" });
  await dialog.getByLabel("Group name").pressSequentially("Board games", { delay: 40 });
  await dialog.getByRole("button", { name: "Next" }).click();
  await page.getByRole("dialog", { name: "Invite people" }).getByRole("button", { name: "Skip" }).click();
  const log = page.getByRole("log", { name: "Messages" });
  await page.getByRole("link", { name: "Group info for Board games" }).waitFor();
  await log.getByRole("button", { name: /Invite people/ }).click();
  const view = page.getByRole("dialog", { name: "Invite people" });
  await view.getByTestId("group-invite-url").waitFor();
  const expiry = view.getByRole("radiogroup", { name: "Link works for" });
  await expiry.scrollIntoViewIfNeeded();
  await pause(page, 2400);
  await checkpoint?.("group-link-30-days");
  caption("“Never” is still a choice");
  await expiry.getByRole("radio", { name: "Never" }).click();
  await pause(page, 1800);
  await checkpoint?.("group-link-never");
}
