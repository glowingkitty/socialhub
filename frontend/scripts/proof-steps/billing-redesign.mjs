export default async function steps(page, { caption, checkpoint }) {
  const gift = page.getByRole("dialog", { name: "You’re one of the first 100" });
  await gift.getByText("€3/month or €30/year", { exact: false }).waitFor();
  caption("The launch gift shows the benefits, end date and optional Plus prices.");
  await checkpoint("gift");

  const url = new URL("/", page.url());
  url.hash = "people";
  url.searchParams.set("theme", new URL(page.url()).searchParams.get("theme") ?? "light");
  await page.goto(url.href);
  await page.getByRole("button", { name: /Open (settings|menu)/i }).click();
  await page.locator('[data-settings-group="plan"]').click();
  const billing = page.locator("section.plans");
  await billing.getByRole("heading", { name: "Plus", exact: true }).waitFor();
  await billing.evaluate((element) => Promise.all(
    element.closest(".settings-page").getAnimations({ subtree: true })
      .filter((motion) => motion.effect.getTiming().iterations !== Infinity)
      .map((motion) => motion.finished.catch(() => {}))
  ));
  caption("Billing shows the current plan and four usage meters.");
  await checkpoint("billing");

  await billing.getByRole("button", { name: "Show all usage" }).click();
  await billing.getByRole("button", { name: "Show less usage" }).waitFor();
  caption("Show all usage expands the other limits.");
  await checkpoint("usage");
  await billing.getByRole("button", { name: "Show less usage" }).click();

  await billing.getByRole("radio", { name: /Yearly/ }).click();
  const max = billing.getByRole("button", { name: "Show Max" });
  await max.click();
  await page.waitForFunction(() => {
    const list = document.querySelector(".plans-tiers");
    const card = list.querySelector('[data-tier="max"]');
    return card.getBoundingClientRect().right <= list.getBoundingClientRect().right + 1
      && card.getBoundingClientRect().left >= list.getBoundingClientRect().left - 1;
  });
  caption("The yearly plan cards snap into view using the page dots.");
  await checkpoint("yearly");
}
