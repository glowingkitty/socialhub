// Proof steps for group invite links (used by proof-capture.mjs, docs/specs/group-invite-links.md):
// an admin opens "Invite via link" (QR code, share, expiry, most joins), then someone opens a link:
// the group's chat blurred behind the join sheet, name and terms, Join group, the joined line.
const pause = (page, ms) => page.waitForTimeout(ms);
const TOKEN = "Kq3v8TzR1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1Oo3PrX";
const KEY = "Zt5Gh8Jk2Lm4Nb6Vc1Xz3Qw7Er9Ty0Ui5Op8As2DfYZ";

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: "Start a new chat" }).click();
  await page.getByRole("dialog", { name: "Say hello to someone" }).getByRole("button", { name: /New group/ }).click();
  const dialog = page.getByRole("dialog", { name: "New group" });
  caption("New group: the name first");
  await dialog.getByLabel("Group name").pressSequentially("Board games", { delay: 40 });
  await dialog.getByRole("button", { name: "Next" }).click();
  caption("Invite people can be skipped: the group starts with only you");
  await pause(page, 1400);
  await page.getByRole("dialog", { name: "Invite people" }).getByRole("button", { name: "Skip" }).click();
  const log = page.getByRole("log", { name: "Messages" });
  caption("Invite people sits at the top of the group's chat");
  await page.getByRole("link", { name: "Group info for Board games" }).waitFor();
  await pause(page, 1200);
  await checkpoint?.("invite-entry");
  await log.getByRole("button", { name: /Invite people/ }).click();
  const view = page.getByRole("dialog", { name: "Invite people" });
  await view.getByTestId("group-invite-url").waitFor();
  caption("The link and its QR code: share or copy. Approve each person who joins is the default");
  await pause(page, 2400);
  await checkpoint?.("invite-link");
  await view.getByRole("radiogroup", { name: "People who can join" }).getByRole("radio", { name: "Up to 10", exact: true }).click();
  caption("Admins can also limit joins, set the expiry, reset the link or turn it off");
  await pause(page, 1600);
  await view.getByRole("button", { name: "Close invite people" }).click();
  caption("Someone asks to join: Accept or Decline right in the chat");
  await log.getByRole("list", { name: "Asking to join" }).getByRole("button", { name: /^Accept/ }).waitFor({ timeout: 15_000 });
  await pause(page, 1800);
  await checkpoint?.("join-request");
  await log.getByRole("list", { name: "Asking to join" }).getByRole("button", { name: /^Accept/ }).click();
  await log.getByText(/joined via invite link/).waitFor();
  caption("Accepted: they're added, end-to-end encrypted. At most 20 members per group");
  await pause(page, 2200);

  caption("Someone opens a group's invite link: the chat, blurred, behind the join sheet");
  await page.goto(new URL(`/g/${TOKEN}#k=${KEY}`, page.url()).href);
  const sheet = page.getByRole("dialog", { name: "Climbing crew" });
  await sheet.waitFor();
  await pause(page, 1600);
  await checkpoint?.("join-sheet");
  const name = sheet.getByLabel("Your name");
  if (await name.isVisible()) {
    caption("No account needed: a name and the terms, right in the sheet");
    await name.pressSequentially("Anna", { delay: 80 });
    await sheet.getByRole("checkbox", { name: /I’m 16 or older and accept the Terms of Use/ }).check();
    await pause(page, 900);
  }
  await sheet.getByRole("button", { name: "Join group" }).click();
  caption("The sheet waits for an admin to accept");
  await pause(page, 1200);
  caption("Joined: the sheet slides away and the group says “You joined via invite link”");
  await page.getByRole("log", { name: "Messages" }).getByText(/joined via invite link/).waitFor();
  await pause(page, 2600);
  await checkpoint?.("joined");
}
