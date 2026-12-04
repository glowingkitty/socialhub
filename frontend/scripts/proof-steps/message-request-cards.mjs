// Proof (component previews): the "Wants to message you" stack and the request chat composer.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const origin = new URL(page.url()).origin;
  const width = page.viewportSize().width;
  await page.goto(`${origin}/dev/preview/MessageRequestCards?chrome=0&width=${width}`);
  caption("Wants to message you: their first message under the card, apart from “say you’ve met”");
  await page.getByTestId("message-request-card").waitFor();
  await pause(page, 1500);
  await checkpoint?.("card");
  caption("Decline is silent (undo in Settings); accept opens the chat");
  await page.getByRole("button", { name: /^Decline message request from/ }).click();
  await pause(page, 1300);
  await checkpoint?.("declined");
  await page.getByRole("button", { name: /^Accept message request from/ }).click();
  await pause(page, 1200);
  caption("Message someone you haven't met: a normal chat; the first message is the request");
  await page.goto(`${origin}/dev/preview/RequestComposer?chrome=0&width=${width}`);
  await page.getByTestId("request-chat-hint").waitFor();
  await page.getByRole("textbox").first().fill("Hi! Saw your pottery post. Fancy a coffee at the market on Saturday?");
  await pause(page, 1200);
  await checkpoint?.("request-chat");
  caption("Sent: it waits in place of the composer until they accept");
  await page.goto(`${origin}/dev/preview/RequestComposer?chrome=0&variant=waiting&width=${width}`);
  await page.getByTestId("request-chat-waiting").waitFor();
  await pause(page, 1300);
  await checkpoint?.("waiting");
}
