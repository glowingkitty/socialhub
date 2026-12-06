// Proof steps for "every Signal form saves" (owner bug, 6 Dec 2026; used by proof-capture.mjs,
// start at --hash people): About me > Ways to reach me > + Signal with a pasted username link
// without https:// (long #eu/ hash), then a username, then a wrong value with its own sentence.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.goto(new URL("/profile", page.url()).href);
  await page.getByRole("tab", { name: "About me", exact: true }).click();
  const ways = page.getByRole("region", { name: "Shared with people who scan your QR" });
  await ways.scrollIntoViewIfNeeded();
  const add = async (value) => {
    await ways.getByRole("button", { name: "Add a way to reach you" }).click();
    await ways.getByRole("combobox", { name: "Type" }).selectOption("signal");
    await ways.getByRole("textbox", { name: "Signal" }).pressSequentially(value, { delay: 12 });
    await ways.getByRole("button", { name: "Save" }).click();
  };
  await add("signal.me/#eu/Zq3n0wW1g8yVb7Hc2mKx5pLr9tUaE4sDjQf6Nh-_iYoBvTzCkGlXuSe1RdA0Ow2JrjWhp528GHd66K6gLGm5AhKSrzpZ3xS9g");
  caption("A pasted Signal username link (even without https://) saves as Signal");
  await pause(page, 1800);
  await checkpoint?.("signal-link-saved");
  await add("name.01");
  caption("A Signal username like name.01 saves too");
  await pause(page, 1600);
  await checkpoint?.("signal-username-saved");
  await add("robin");
  caption("A wrong value says what is wrong, never “Couldn’t save. Try again.”");
  await pause(page, 1800);
  await checkpoint?.("signal-mistake");
}
