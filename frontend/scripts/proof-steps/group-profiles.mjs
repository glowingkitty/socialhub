// Proof steps for profiles from a group chat (Marco, 6 Dec 2026; docs/specs/group-chats.md
// "Profiles from a group"): tap a member's name in a group → their profile with Block · Report;
// a guest's name → the guest card ("Guest"), Message → a one-to-one chat with the guest.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const log = page.getByRole("log", { name: "Messages" });
  caption("In a group chat, tap someone's name or photo");
  await page.getByRole("button", { name: /^Open conversation with Friday Makers/ }).first().click();
  await pause(page, 1400);
  await log.getByRole("button", { name: /^Open christopher’s profile$/i }).first().click();
  caption("Their profile opens: private details only because you're connected; Block and Report");
  await page.getByRole("heading", { level: 1, name: "Christopher" }).waitFor();
  await pause(page, 2200);
  await checkpoint?.("member-profile");

  caption("Guests too: a group where Anna joined by link without an account");
  await page.goto(new URL("/#chats", page.url()).href);
  await page.getByRole("button", { name: "Start a new chat" }).click();
  await page.getByRole("dialog", { name: "Say hello to someone" }).getByRole("button", { name: /New group/ }).click();
  await page.getByRole("dialog", { name: "New group" }).getByLabel("Group name").fill("Board games");
  await page.getByRole("dialog", { name: "New group" }).getByRole("button", { name: "Next" }).click();
  await page.getByRole("dialog", { name: "Invite people" }).getByRole("button", { name: "Skip" }).click();
  await log.getByRole("button", { name: /Invite people/ }).click();
  await page.getByRole("dialog", { name: "Invite people" }).getByRole("button", { name: "Close invite people" }).click();
  await log.getByRole("button", { name: "Accept Anna" }).click({ timeout: 15_000 });
  await log.getByText("Hi all, thanks for having me!").waitFor();
  await pause(page, 1400);
  await checkpoint?.("guest-message");
  await log.getByRole("button", { name: "Open Anna’s profile" }).click();
  caption("A guest's card: their name, a placeholder picture and “Guest”");
  await page.locator("[data-profile-tag]").waitFor();
  await pause(page, 2400);
  await checkpoint?.("guest-profile");
  caption("Message starts a one-to-one chat with the guest");
  await page.getByRole("button", { name: "Message", exact: true }).click();
  await page.getByRole("textbox", { name: "Message", exact: true }).pressSequentially("Hi Anna, welcome!", { delay: 40 });
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await pause(page, 1800);
  await checkpoint?.("guest-chat");
}
