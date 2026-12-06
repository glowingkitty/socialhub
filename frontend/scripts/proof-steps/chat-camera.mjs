// Proof steps for the chat camera (used by proof-capture.mjs --fake-camera, tests/flows/chat-camera.spec.ts):
// the composer with the camera button between the emoji button and the microphone, the in-app
// camera, a photo taken, the media preview with a caption, and the message in the chat.
export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  caption("The camera button sits next to the emoji button, left of the microphone");
  await page.getByRole("button", { name: "Take a photo or video" }).waitFor();
  await page.waitForTimeout(900);
  await checkpoint("composer");
  await page.getByRole("button", { name: "Take a photo or video" }).click();
  const cam = page.getByRole("dialog", { name: "Camera" });
  const shutter = cam.getByRole("button", { name: "Take a photo" });
  await shutter.waitFor();
  await page.waitForFunction(() => !document.querySelector('dialog[aria-label="Camera"] button[aria-label="Take a photo"]')?.disabled);
  await page.waitForTimeout(800);
  caption("Tap for a photo, hold or choose Video to record");
  await checkpoint("camera");
  await shutter.click();
  const preview = page.getByRole("dialog", { name: "Send to Christopher" });
  await preview.getByRole("img", { name: "Photo preview" }).waitFor();
  await page.waitForTimeout(600);
  caption("The photo opens in the normal media preview, encrypted on send");
  await preview.getByRole("textbox", { name: "Caption" }).fill("Taken just now");
  await checkpoint("preview");
  await preview.getByRole("button", { name: "Send", exact: true }).click();
  await page.getByRole("log", { name: "Messages" }).getByText("Taken just now").waitFor({ timeout: 30000 });
  await page.waitForTimeout(800);
}
