// Proof steps for calls in the chat history (owner correction, 30 Nov 2026): every call is a
// centred system line like the group events, stacked in time order between the messages.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const open = async () => {
    await page.getByRole("button", { name: /^Open conversation with Lena(,|$)/ }).first().click();
    await page.getByRole("log", { name: "Messages" }).waitFor();
  };
  await open();
  const call = page.getByRole("button", { name: "Voice call with Lena" });
  caption("A call that is answered");
  await call.click();
  await page.getByRole("dialog", { name: /^Call with / }).getByRole("status").filter({ hasText: /^0:0\d$/ }).waitFor({ timeout: 10_000 });
  await pause(page, 2500);
  await page.getByRole("button", { name: "End call" }).click();
  await pause(page, 3000);
  caption("One cancelled while it rings");
  await call.click();
  await pause(page, 1200);
  await page.getByRole("button", { name: "End call" }).click();
  await pause(page, 3000);
  await page.getByRole("textbox", { name: "Message", exact: true }).fill("Sorry, wrong button!");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  caption("An incoming call, declined");
  await page.goto(page.url().replace(/[?#].*$/, "") + "?call=incoming&caller=Lena#chats");
  await page.getByRole("alertdialog").waitFor();
  await pause(page, 1200);
  await page.getByRole("button", { name: "Decline call from Lena" }).click();
  await pause(page, 3000);
  await open();
  caption("Each call is a quiet system line, one below the other, between the messages");
  await pause(page, 2600);
  await checkpoint?.("history");
}
