// Proof steps for the read-aloud button on the real (staging) build, used by proof-capture.mjs with
// --base <staging URL>. Uses the permanent, hidden call pair (docs/specs/test-accounts.md
// "Two-device call pair"), which is connected and signs in with a password only:
//   set -a; source ~/.config/socialhub/call-pair.env; set +a   # SH_CALL_PAIR_PASSWORD
// An unrecorded browser signs in as call-device-b and sends a short and a longer text; the recorded
// page (call-device-a) opens the chat and shows the incoming bubbles with the compact read-aloud
// control at the bottom left and the sent time at the bottom right.
const pause = (page, ms = 900) => page.waitForTimeout(ms);
const emailA = process.env.SH_CALL_PAIR_EMAIL_A ?? "call-device-a@example.org";
const emailB = process.env.SH_CALL_PAIR_EMAIL_B ?? "call-device-b@example.org";

async function logIn(page, email) {
  const password = process.env.SH_CALL_PAIR_PASSWORD;
  if (!password) throw new Error("source ~/.config/socialhub/call-pair.env first");
  await page.getByRole("button", { name: /^Sign up(?: to sync)?$|^Log in$/ }).first().click();
  const tab = page.getByRole("tab", { name: "Log in" });
  if (await tab.count()) await tab.click();
  const form = page.getByRole("form", { name: "Log in" });
  await form.getByLabel("Email").fill(email);
  await form.getByLabel("Password").fill(password);
  await form.getByRole("button", { name: "Log in with password" }).click();
  await page.locator("html[data-signed-in]").waitFor({ state: "attached", timeout: 60_000 });
}

async function openChatWith(page, origin, search, name) {
  await page.goto(`${origin}/${search}#chats`);
  await page.getByRole("button", { name: new RegExp(name, "i") }).first().click({ timeout: 30_000 });
}

export default async function steps(page, { caption, checkpoint }) {
  const base = new URL(page.url());
  const stamp = new Date().toISOString().slice(11, 16);
  const short = "Hi!";
  const long = `Thanks for today (${stamp}). The garden looked lovely and the soup was great.`;

  const other = await page.context().browser().newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
  try {
    const b = await other.newPage();
    await b.goto(`${base.origin}/#chats`);
    await logIn(b, emailB);
    await openChatWith(b, base.origin, "", "call-device-a|device a");
    for (const text of [short, long]) {
      await b.getByRole("textbox", { name: "Message", exact: true }).fill(text);
      await b.getByRole("button", { name: "Send", exact: true }).click();
      await b.getByRole("log", { name: "Messages" }).getByText(text, { exact: true }).last().waitFor({ timeout: 30_000 });
    }
  } finally {
    await other.close();
  }

  await logIn(page, emailA);
  await openChatWith(page, base.origin, base.search, "call-device-b|device b");
  const log = page.getByRole("log", { name: "Messages" });
  await log.getByText(long, { exact: true }).waitFor({ timeout: 60_000 });
  await log.getByRole("button", { name: "Read aloud" }).last().scrollIntoViewIfNeeded();
  caption("Staging: incoming texts show a small read-aloud button at the bottom left; the time stays at the bottom right.");
  await pause(page, 1500);
  await checkpoint("incoming-bubbles");
  await log.getByRole("button", { name: "Read aloud" }).last().click();
  caption("On the web, read-aloud points to the app: the on-device voices run in the iPhone, iPad and Mac app.");
  await pause(page, 1200);
  await checkpoint("read-aloud-app-sheet");
}
