// Event address and sign-ups in the demo (docs/specs/events-projects.md "Address and sign-ups"):
// the composer's "Who sees the address", "Approve each sign-up" and the sign-up questions, then
// the created event. The other side (area circle, sign-up form, host approval) needs a second
// account: tests/real/events.spec.ts "a house party" records it against the real backend.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: "Add event", exact: true }).click();
  const form = page.getByRole("form", { name: "Create event" });
  caption("A house party: the address only for people who sign up");
  await form.getByLabel("Event name").pressSequentially("House party", { delay: 25 });
  await form.getByLabel("Start time").fill("20:00");
  await form.getByLabel("End time").fill("23:30");
  await form.getByLabel("Address", { exact: true }).pressSequentially("Kastanienallee 12, Berlin", { delay: 20 });
  const choice = form.getByTestId("address-choice");
  await choice.scrollIntoViewIfNeeded();
  await pause(page, 1600);
  await checkpoint?.("address-choice");
  caption("Private audiences: only the people who can see the event see the address");
  await form.getByRole("radio", { name: /^Close friends/ }).check();
  await pause(page, 1400);
  await form.getByRole("radio", { name: /^Everyone/ }).check();
  const signup = form.getByTestId("signup-settings");
  await signup.scrollIntoViewIfNeeded();
  caption("Approve each sign-up, and questions for the sign-up form");
  await form.getByLabel("Approve each sign-up").check();
  await form.getByRole("button", { name: "Add a question" }).click();
  await form.getByRole("textbox", { name: "Question 1" }).pressSequentially("What will you bring?", { delay: 25 });
  await form.getByRole("button", { name: "Add a question" }).click();
  await form.getByRole("textbox", { name: "Question 2" }).pressSequentially("Anything we should know?", { delay: 25 });
  await form.getByRole("group", { name: "Question 2" }).getByLabel("Required").uncheck();
  await signup.scrollIntoViewIfNeeded();
  await pause(page, 1600);
  await checkpoint?.("signup-settings");
  await form.getByRole("button", { name: "Create event", exact: true }).click();
  const pane = page.getByRole("region", { name: "Event details", exact: true });
  await pane.getByRole("heading", { name: "House party", exact: true }).waitFor();
  caption("The host sees the address; others see an area until they are accepted");
  await pause(page, 1800);
  await checkpoint?.("event-detail");
  await pane.getByRole("button", { name: /^See who’s coming/ }).scrollIntoViewIfNeeded();
  await pane.getByRole("button", { name: /^See who’s coming/ }).click();
  caption("Only the host sees the list and the answers");
  await pause(page, 1600);
  await checkpoint?.("host-list");
}
