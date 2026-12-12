// Proof steps for group calls (Marco, 6 Dec 2026; docs/specs/calls.md "Group calls"): a peer-to-peer
// mesh, up to 3 with video and 6 in a call. Demo mode: members join one after another, the video
// seats, the same security code for everyone, leaving writes the history lines; an incoming group
// call is declined and joined again from the header's Join button.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const screen = page.getByRole("dialog", { name: "Group call in Friday Makers" });
  const tiles = screen.getByRole("list", { name: "People in the call" }).getByRole("listitem");
  const open = async () => {
    await page.getByRole("button", { name: /^Open conversation with Friday Makers, group/ }).click();
    await page.getByRole("log", { name: "Messages" }).waitFor();
    // The "Get notified when … replies" prompt covers the header when it shows.
    const notNow = page.getByRole("button", { name: "Not now", exact: true });
    if (await notNow.waitFor({ timeout: 2500 }).then(() => true, () => false)) await notNow.click();
  };
  await open();
  caption("Group chats have a call button: hold it for a video call");
  await pause(page, 1200);
  await page.getByRole("button", { name: "Call Friday Makers" }).click({ button: "right" });
  caption("Members join one by one; up to 3 with video, the others audio only");
  await tiles.nth(3).waitFor({ timeout: 15_000 });
  await pause(page, 2500);
  await checkpoint?.("video");
  caption("Verify encryption: everyone in the call sees the same four");
  await screen.getByRole("button", { name: "Call options" }).click();
  await screen.getByRole("menuitem", { name: "Verify encryption" }).click();
  await pause(page, 2200);
  await checkpoint?.("verify");
  await screen.getByRole("group", { name: /^Security code: / }).getByRole("button", { name: "Done" }).click();
  await pause(page, 800);
  await screen.getByRole("button", { name: "Leave call" }).click();
  caption("Leaving writes the group call lines in the chat");
  await pause(page, 3000);
  await checkpoint?.("history");

  caption("An incoming group call, declined: the header then offers Join");
  await page.goto(page.url().replace(/[?#].*$/, "") + "?call=incoming&chat=makers#chats");
  await page.getByRole("alertdialog", { name: "Friday Makers" }).waitFor();
  await pause(page, 2000);
  await checkpoint?.("incoming");
  await page.getByRole("button", { name: "Decline the call in Friday Makers" }).click();
  await open();
  const join = page.getByRole("button", { name: /^Join the voice call in Friday Makers/ });
  await join.waitFor();
  await pause(page, 1800);
  await checkpoint?.("join");
  await join.click();
  await tiles.nth(2).waitFor({ timeout: 10_000 });
  await pause(page, 2000);
}
