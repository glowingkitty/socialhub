// Proof steps for People and Posts in widening circles (used by proof-capture.mjs): People from
// close friends nearby out to other people, a close friend's profile without Follow and with
// the "We both have met" tab, the private "Only visible to you" messengers, an unmet profile
// with Follow, Posts in the same circles, and the bars coming back after scrolling stops.
const pause = (page, ms) => page.waitForTimeout(ms);

async function slowScroll(page, distance, steps = 10) {
  for (let i = 0; i < steps; i++) {
    await page.mouse.wheel(0, distance / steps);
    await pause(page, 60);
  }
}

export default async function steps(page, { device, width, height, caption, checkpoint }) {
  await page.goto(new URL("/#people", page.url()).href);
  await page.locator("#main-content .section-group").first().waitFor();
  await page.mouse.move(width / 2, height / 2);
  caption("People: close friends nearby first, then people you've met, then other cities");
  await pause(page, 1200);
  await checkpoint?.("people-circles");
  await slowScroll(page, height * 2.2, 16);
  caption("Everyone you haven't met comes last: Other people (demo profiles included)");
  await pause(page, 900);
  caption("Scrolling stopped: the bars come back after about 2.5 seconds");
  await pause(page, 3200);
  await checkpoint?.("bars-back");

  await page.goto(new URL("/people?person=marco", page.url()).href);
  const pane = page.locator(".context-pane");
  await pane.locator(".profile-header").waitFor();
  caption("A close friend: Message and the connection menu, no Follow");
  await pause(page, 1500);
  await checkpoint?.("close-friend-no-follow");
  await pane.getByRole("tab", { name: "We both have met", exact: true }).click();
  caption("We both have met: only real shared connections");
  await pause(page, 1500);
  await checkpoint?.("mutuals");
  await pane.getByRole("tab", { name: "About me", exact: true }).click();
  const card = pane.locator(".private-messengers");
  await card.scrollIntoViewIfNeeded();
  caption("Your ways to reach Marco: only visible to you");
  await pause(page, 900);
  await card.getByRole("button", { name: /^Add a way to reach/ }).click();
  await card.getByRole("combobox", { name: "Type" }).selectOption("signal");
  await card.getByRole("textbox", { name: "Signal" }).pressSequentially("+49 151 5550101", { delay: 40 });
  await card.getByRole("button", { name: "Save", exact: true }).click();
  await pause(page, 1400);
  await card.scrollIntoViewIfNeeded();
  await checkpoint?.("private-messengers");

  await page.goto(new URL("/people?person=amina", page.url()).href);
  await pane.locator(".profile-header").waitFor();
  caption("Someone you haven't met: Follow and We've met");
  await pause(page, 1500);
  await checkpoint?.("unmet-follow");

  await page.goto(new URL("/#posts", page.url()).href);
  await page.locator("#main-content .section-group").first().waitFor();
  caption("Posts: the same circles, by author");
  await pause(page, 1200);
  await checkpoint?.("posts-circles");
  await slowScroll(page, height * 1.5, 12);
  await pause(page, 3000);
  if (device === "laptop") await pause(page, 300);
}
