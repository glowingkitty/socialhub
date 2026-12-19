import { expect, test } from "@playwright/test";
import { preview } from "../helpers";

test.use({ locale: "en-US" });

test("an imported event says where to change it and links to its own page", async ({ page }) => {
  await preview(page, "ImportedFooter");
  const footer = page.getByTestId("imported-footer");
  await expect(footer).toContainText("Imported automatically. Organising this? Change it at the source, and updates appear here within about 15 minutes.");
  await expect(footer.getByRole("link", { name: "Open this event at the source" })).toHaveAttribute("href", /^https:\/\/events\.ccc\.de\/.+\/event\//);
});

test("the ticket badge reads Ticket required", async ({ page }) => {
  await preview(page, "TicketBadge");
  await expect(page.getByText("Ticket required", { exact: true })).toBeVisible();
});
