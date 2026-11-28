// Proof steps for real events and projects (docs/specs/events-projects.md), used by
// proof-capture.mjs: create an external event (address required, the online nudge), open it,
// answer going / interested, add it to the calendar, then create a project on the profile.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: "Add event", exact: true }).click();
  const form = page.getByRole("form", { name: "Create event" });
  caption("Create an event: title, description, start and end in your time zone");
  await form.getByLabel("Event name").pressSequentially("Riverside clean-up", { delay: 25 });
  await form.getByLabel("Description").fill("Gloves and bags provided. Tea afterwards.");
  await form.getByLabel("Start time").fill("10:00");
  await form.getByLabel("End time").fill("12:30");
  await pause(page, 600);
  await form.getByRole("button", { name: "Create event", exact: true }).click();
  caption("A physical address is required: events are about meeting in person");
  await pause(page, 1500);
  await checkpoint?.("address-required");
  await form.getByRole("radio", { name: "Online", exact: true }).check();
  await form.locator(".item-nudge").scrollIntoViewIfNeeded();
  caption("Online is possible, but first a gentle nudge to meet in person");
  await pause(page, 2200);
  await checkpoint?.("online-nudge");
  await form.getByRole("button", { name: "Meet in person instead" }).click();
  await form.getByLabel("Address", { exact: true }).pressSequentially("Spreeufer, Berlin", { delay: 25 });
  await form.getByLabel("This event is on an external platform").check();
  await form.getByLabel("Link to the event page").fill("https://lu.ma/riverside");
  caption("External event: the link is kept, the page is never fetched");
  await pause(page, 1500);
  await checkpoint?.("external-link");
  await form.getByRole("button", { name: "Create event", exact: true }).click();
  const pane = page.getByRole("region", { name: "Event details", exact: true });
  await pane.getByRole("heading", { name: "Riverside clean-up", exact: true }).waitFor();
  caption("The event page: Public badge, Tickets / details on lu.ma, the address");
  await pause(page, 1800);
  await checkpoint?.("event-detail");
  await pane.getByRole("button", { name: "Join event", exact: true }).click();
  caption("Going: plain counts for everyone");
  await pause(page, 1400);
  await pane.getByRole("button", { name: "Interested", exact: true }).click();
  caption("Interested instead; pressing it again leaves");
  await pause(page, 1400);
  await checkpoint?.("rsvp");
  await pane.getByRole("button", { name: "Add to calendar", exact: true }).scrollIntoViewIfNeeded();
  caption("Add to calendar (.ics), see who's coming, edit or delete as the host");
  await pause(page, 1800);
  await checkpoint?.("host-actions");
  await page.goto(new URL("/profile", page.url()).href);
  await page.getByRole("tab", { name: "Projects", exact: true }).click();
  await page.getByRole("button", { name: "Create project", exact: true }).click();
  const project = page.getByRole("form", { name: "Create project" });
  caption("Projects: title, description, photos and videos, links, who sees it");
  await project.getByLabel("Project name").pressSequentially("Repair café", { delay: 25 });
  await project.getByLabel("Description").fill("Fixing things together every month.");
  await project.getByRole("button", { name: "Add a link" }).click();
  await project.getByLabel("Link 1", { exact: true }).fill("https://example.org/repair");
  await project.getByLabel("Label", { exact: true }).fill("Plan");
  await project.getByRole("radio", { name: /^People you’ve met/ }).check();
  await pause(page, 1200);
  await checkpoint?.("project-composer");
  await project.getByRole("button", { name: "Create project", exact: true }).click();
  await page.getByRole("button", { name: "View project Repair café", exact: true }).click();
  caption("The project page with its audience and link");
  await pause(page, 1800);
  await checkpoint?.("project-detail");
}
