// Proof steps for group chats (used by proof-capture.mjs, docs/specs/group-chats.md): "New group"
// in the plus chooser, choose people and a name, the group with its first line, group info
// (rename, add, make admin), the Groups filter.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with / }).first().waitFor();
  await page.getByRole("button", { name: "Start a new chat" }).click();
  caption("The plus opens the chooser; New group is its first entry");
  await pause(page, 1300);
  await page.getByRole("dialog", { name: "Say hello to someone" }).getByRole("button", { name: /New group/ }).click();
  const dialog = page.getByRole("dialog", { name: "New group" });
  caption("First the group's name (required; checked against the guidelines), photo optional");
  await dialog.getByRole("button", { name: "Next" }).click();
  await pause(page, 900);
  await dialog.getByLabel("Group name").pressSequentially("Supper club", { delay: 60 });
  await pause(page, 700);
  await checkpoint?.("name");
  await dialog.getByRole("button", { name: "Next" }).click();
  const invite = page.getByRole("dialog", { name: "Invite people" });
  caption("Invite people: the 4 you chatted with most recently, or search for more");
  await pause(page, 1200);
  const recent = invite.getByRole("group", { name: "People" }).getByRole("checkbox");
  for (let i = 0; i < 2; i++) {
    await recent.nth(i).click();
    await pause(page, 450);
  }
  await invite.getByRole("searchbox").pressSequentially("Ben", { delay: 60 });
  await invite.getByRole("checkbox", { name: /^Ben/ }).first().click();
  await pause(page, 600);
  await checkpoint?.("choose-people");
  await invite.getByRole("button", { name: "Create group" }).click();
  await page.getByRole("link", { name: "Group info for Supper club" }).waitFor();
  caption("The group opens with a line for each change");
  await page.getByRole("textbox", { name: "Message", exact: true }).pressSequentially("Dinner on Friday?", { delay: 40 });
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await pause(page, 1200);
  await checkpoint?.("group-chat");
  await page.getByRole("link", { name: "Group info for Supper club" }).click();
  const info = page.getByRole("dialog", { name: "Group info" });
  caption("Group info: members, admins, rename, photo, mute, leave");
  await pause(page, 1400);
  await checkpoint?.("group-info");
  await info.getByRole("button", { name: "Options for Lena" }).click();
  await pause(page, 600);
  await info.getByRole("button", { name: "Make admin" }).click();
  caption("Admins manage the group; the creator stays an admin");
  await pause(page, 1200);
  await info.getByRole("button", { name: "Close group info" }).click();
  await pause(page, 900);
  await page.goto(page.url().replace(/[?#].*$/, "") + "#chats");
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  const panel = page.getByRole("dialog", { name: "Filter chats", exact: true });
  await panel.getByRole("tab", { name: "Groups", exact: true }).click();
  await panel.getByRole("button", { name: "Show results", exact: true }).click();
  caption("The Groups filter: group photos or generated avatars, names, latest line");
  await pause(page, 1600);
  await checkpoint?.("groups-filter");
}
