// Proof steps for the group sheets (16 Dec 2026): "New group" as a bottom sheet with pinned
// actions, and the invite link sheet.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { device, checkpoint }) {
  await page.context().grantPermissions(["clipboard-read", "clipboard-write"]);
  await page.getByRole("button", { name: "Start a new chat" }).click();
  await page.getByRole("dialog", { name: "Say hello to someone" }).getByRole("button", { name: /New group/ }).click();
  const dialog = page.getByRole("dialog", { name: "New group" });
  await dialog.getByLabel("Group name").pressSequentially("Board games", { delay: 40 });
  await dialog.getByRole("button", { name: "Next" }).click();
  const invite = page.getByRole("dialog", { name: "Invite people" });
  await invite.getByRole("checkbox").first().click();
  await pause(page, 1200);
  await checkpoint?.("invite-people");
  await invite.getByRole("button", { name: "Skip" }).click();
  await page.getByRole("link", { name: "Group info for Board games" }).waitFor();
  await page.getByRole("log", { name: "Messages" }).getByRole("button", { name: /Invite people/ }).click();
  const link = page.getByRole("dialog", { name: "Invite people" });
  await link.getByTestId("group-invite-url").waitFor();
  await pause(page, 1200);
  await checkpoint?.("invite-link");
  await link.getByRole("button", { name: "Copy link" }).click();
  await pause(page, 500);
  await link.getByRole("button", { name: "Turn off link" }).scrollIntoViewIfNeeded();
  await pause(page, 1200);
  await checkpoint?.(`invite-link-bottom`);
}
