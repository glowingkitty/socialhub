// Proof: "Summarize" on a long message with a stand-in browser model: cancel sticks, then the summary
// with its "Local AI summary" heading and on-device footer.
export default async function steps(page, { caption, checkpoint }) {
  await page.evaluate(() => Object.defineProperty(globalThis, "Summarizer", { configurable: true, value: {
    availability: async () => "available",
    create: async () => ({ destroy: () => {}, summarize: async () => {
      await new Promise((done) => setTimeout(done, 2500));
      return "The workshop moves to Friday in the big room; please set out the tables at five.";
    } }),
  } }));
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const lines = ["The workshop moves to Friday because the big room is free then.",
    "We have the big room this time, so we can fit twelve people.", "Please set out the tables at five, before the others arrive.",
    "The little lamp is in the cupboard next to the sink.", "The key goes back to reception when we leave.",
    "Keep the soldering station unplugged until someone is watching it."];
  await page.getByRole("textbox", { name: "Message", exact: true }).fill(lines.join("\n"));
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const log = page.getByRole("log", { name: "Messages" });
  const sent = log.locator(".chat-message-row").filter({ hasText: lines[5] }).last();
  await sent.waitFor();
  const row = log.locator(`.chat-message-row[data-message-id="${await sent.getAttribute("data-message-id")}"]`);
  const summarize = async () => {
    await row.click({ button: "right" });
    await page.locator(".chat-message-menu").getByRole("button", { name: "Summarize" }).click();
  };
  caption("Summarize, then Cancel: it stays cancelled");
  await summarize();
  const progress = row.getByRole("status").filter({ hasText: "Summarising…" });
  await progress.waitFor();
  await page.waitForTimeout(700);
  await checkpoint("working");
  await progress.getByRole("button", { name: "Cancel" }).click();
  await page.waitForTimeout(3000);
  caption("Started again by hand: Local AI summary, processed on device");
  await summarize();
  await row.getByRole("heading", { name: "Local AI summary" }).waitFor();
  await page.waitForTimeout(1500);
  await checkpoint("summary");
}
