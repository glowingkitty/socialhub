export default async function steps(page, { caption, checkpoint }) {
  const panel = new URL("/?panel=space:xhain#spaces", page.url());
  await page.goto(panel.href);
  await page.getByRole("tab", { name: "Events", exact: true }).click();
  const linked = page.locator(".space-linked-events").getByRole("button", { name: "View Neurodivergent Crafting Night" });
  await linked.waitFor();
  caption("The xHain space lists its linked event with the event card.");
  await checkpoint?.("space-linked-events");
  await page.getByRole("button", { name: "Options", exact: true }).click();
  await page.getByRole("button", { name: "Request removal", exact: true }).click();
  const form = page.getByRole("dialog", { name: "Request removal" });
  await form.getByRole("radio", { name: "Wrong information" }).check();
  await form.getByRole("textbox", { name: /Explain why/ }).fill("Please check the opening hours.");
  caption("A visitor can request a review without sharing a contact email.");
  await checkpoint?.("space-removal-request");
  await form.getByRole("checkbox", { name: /in good faith/ }).check();
  await form.getByRole("button", { name: "Send request" }).click();
  await form.getByText("A person will review your request.", { exact: true }).waitFor();
  caption("The confirmation gives the visitor a reference.");
  await checkpoint?.("space-removal-receipt");
  await form.getByRole("button", { name: "Close", exact: true }).click();
  await linked.click();
  await page.getByRole("heading", { name: "Neurodivergent Crafting Night", exact: true }).waitFor();
  await page.getByRole("button", { name: "Options", exact: true }).click();
  await page.getByRole("button", { name: "Request removal", exact: true }).waitFor();
  caption("The linked event has its own removal request.");
  await checkpoint?.("event-removal-menu");
}
