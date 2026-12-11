// Generated preview images. The fixture supplies a sensitive verdict for the reveal interaction.
export default async function (page, { caption, checkpoint }) {
  await page.route("**/private-photo/check.worker.ts*", (route) => route.fulfill({
    contentType: "application/javascript",
    body: `self.onmessage = ({data}) => self.postMessage({id: data.id, result: "image_explicit"});`,
  }));
  await page.goto(new URL("/dev/preview/ChatMediaGrid?chrome=0&variant=stranger", page.url()).href);
  const reveal = page.getByRole("button", { name: "Tap to reveal" });
  await reveal.waitFor();
  await page.waitForFunction(() => {
    const image = document.querySelector(".chat-photo-covered img");
    return image instanceof HTMLImageElement && image.complete && image.naturalWidth > 0;
  });
  caption("The sensitive verdict fixture shows a covered photo.");
  await checkpoint("covered");
  await reveal.click();
  await page.getByRole("button", { name: "Open photo 1 of 1" }).waitFor();
  caption("Tap to reveal opens access to the photo.");
  await checkpoint("revealed");
  await page.goto(new URL("/dev/preview/ProfileImagePicker?chrome=0&variant=faceCrop", page.url()).href);
  const zoom = page.getByRole("slider", { name: "Crop your private photo zoom" });
  await zoom.waitFor();
  if (await zoom.inputValue() !== "140") throw new Error("Expected suggested framing");
  caption("The suggested framing is the starting point for the adjustable crop.");
  await checkpoint("suggested-crop");
}
