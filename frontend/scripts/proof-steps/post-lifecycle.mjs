import chatVideo from "./chat-video-loop.mjs";
import receipt from "./post-report-receipt.mjs";
import profilePins from "./profile-post-pins.mjs";

export default async function steps(page, proof) {
  const base = page.url();
  await receipt(page, proof);
  await page.goto(new URL("/#chats", base).href);
  await chatVideo(page, proof);
  await profilePins(page, proof);
}
