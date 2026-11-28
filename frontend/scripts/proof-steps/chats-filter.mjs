// Proof steps for the Chats filter (used by proof-capture.mjs): one list of all chats, the
// existing filter with All / Close friends / People you've met / Groups, the count badge and
// the "Filtered: … · Clear" hint.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with / }).first().waitFor();
  caption("All chats in one list: no profile sections");
  await pause(page, 1400);
  await checkpoint?.("all-chats");
  const trigger = page.getByRole("button", { name: "Search and filter", exact: true });
  await trigger.click();
  const panel = page.getByRole("dialog", { name: "Filter chats", exact: true });
  caption("The existing filter: All, Close friends, People you've met, Groups, Unread only");
  await pause(page, 1200);
  await panel.getByRole("tab", { name: "Close friends", exact: true }).click();
  await pause(page, 700);
  await checkpoint?.("filter-panel");
  await panel.getByRole("button", { name: "Show results", exact: true }).click();
  caption("Filtered: a count on the filter button and a Clear hint above the list");
  await pause(page, 1500);
  await checkpoint?.("filtered");
  await trigger.click();
  await panel.getByRole("tab", { name: "People you’ve met", exact: true }).click();
  await panel.getByRole("button", { name: "Unread only", exact: true }).click();
  await panel.getByRole("button", { name: "Show results", exact: true }).click();
  caption("Two filters: the badge shows 2");
  await pause(page, 1500);
  await checkpoint?.("two-filters");
  await page.locator(".filtered-hint").getByRole("button", { name: "Clear", exact: true }).click();
  caption("Clear: back to all chats");
  await pause(page, 1400);
}
