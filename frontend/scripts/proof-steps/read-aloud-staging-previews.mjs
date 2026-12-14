// Read-aloud proof against the deployed staging bundle's demo screens, used by proof-capture.mjs with
// --base https://socialhub.glowingkitty.com/ (the staging build serves /dev/preview). No accounts.
// Shows: the compact read-aloud button at the bottom left of incoming text with the time at the
// bottom right (Lena's chat with "Yesterday", a one-word bubble with a long date, a run of short
// texts), and the voice transcript fading from muted grey to the theme's text colour, no fill.
const pause = (page, ms = 900) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  const current = new URL(page.url());
  const theme = current.searchParams.get("theme") ?? "light";
  const url = (path) => {
    const value = new URL(path, current.origin);
    value.searchParams.set("theme", theme);
    return value.href;
  };

  const bubbles = [
    ["default", "An incoming text: read-aloud at the bottom left, the time at the bottom right."],
    ["shortOlder", "A one-word message with a long date: the button stays left, clearly apart from the date."],
    ["edited", "An older, edited message from Lena: same layout."],
    ["long", "A longer message in a group: same layout."],
  ];
  for (const [variant, text] of bubbles) {
    await page.goto(url(`/dev/preview/MessageBubble?chrome=0${variant === "default" ? "" : `&variant=${variant}`}`));
    await page.getByRole("button", { name: "Read aloud" }).waitFor();
    caption(`Staging build: ${text}`);
    await pause(page, 900);
    await checkpoint(`bubble-${variant.toLowerCase()}`);
  }

  await page.goto(url("/dev/preview/ChatFiles?chrome=0"));
  await page.getByRole("button", { name: "Play voice message" }).click();
  const transcript = page.getByLabel("Transcript");
  await transcript.locator("[data-spoken]").first().waitFor();
  caption("Voice transcript while playing: unspoken words muted grey, spoken words in the normal text colour, no background.");
  await checkpoint("voice-progress");
  await transcript.locator("[data-spoken]").filter({ hasText: "mit" }).waitFor({ timeout: 30_000 }).catch(() => {});
  await checkpoint("voice-later");
}
