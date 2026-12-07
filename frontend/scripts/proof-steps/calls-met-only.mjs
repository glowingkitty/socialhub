const pause = (page, ms) => page.waitForTimeout(ms);

// Calls only between people marked as met (owner, 6 Dec 2026; docs/specs/calls.md).
export default async function steps(page, { caption, checkpoint }) {
  await page.goto(new URL(page.url()).origin + "/#people");
  const accept = page.getByRole("button", { name: /^Accept message request from / }).first();
  await accept.waitFor();
  caption("Someone you haven't met sent a message request");
  await pause(page, 1400);
  await accept.click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  // The notification card would cover the header (and the hint) on a phone.
  const notNow = page.getByRole("button", { name: "Not now", exact: true }).first();
  if (await notNow.waitFor({ timeout: 2500 }).then(() => true, () => false)) await notNow.click();
  caption("Accepted: you can write to each other, but the call button is dimmed");
  await pause(page, 1500);
  await checkpoint?.("locked");
  await page.getByTestId("chat-call").click({ force: true });
  caption("Tapping it explains: calls are for people you've met in person");
  await pause(page, 600);
  await checkpoint?.("hint");
  await pause(page, 3200);
  await page.getByRole("textbox", { name: "Message", exact: true }).fill("See you Sunday!");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  caption("Writing still works");
  await pause(page, 1400);
  await page.goto(new URL(page.url()).origin + "/#chats");
  await page.getByRole("button", { name: /^Open conversation with Lena(,|$)/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  caption("Lena: met in person, so the call button calls");
  await pause(page, 1400);
  await checkpoint?.("met");
  await page.getByRole("button", { name: "Call Lena" }).click();
  await pause(page, 2400);
  await checkpoint?.("calling");
}
