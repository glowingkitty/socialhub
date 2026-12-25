import { expect, test } from "@playwright/test";
import { events, healthy, listen } from "../helpers";
import { openRefined } from "../refined";

// Projects in the refined design (docs/ui/refined, PhProj*, PhMyProj, PhProjNew, PhProjEdit).

test("an opened project: people, one wide button, and only sections that work today", async ({ page }) => {
  await openRefined(page, "ProjectDetail", "art");
  const project = page.locator(".project-open");
  await expect(project.getByRole("heading", { level: 1, name: "An open sketchbook" })).toBeVisible();
  await expect(project.getByRole("button", { name: "Lena +2" })).toBeVisible();
  await expect(project.getByRole("tab")).toHaveText(["Posts", "About", "Events"]);
  // Nothing stores these yet, so nothing offers them.
  await expect(project.getByRole("button", { name: /^(Join|Follow|Like|Comment)/ }).and(page.locator(".action-row *, .project-open-people *"))).toHaveCount(0);
  const share = project.locator(".action-row").getByRole("button", { name: "Share", exact: true });
  expect((await share.boundingBox())!.width).toBeGreaterThan(150);
  await project.getByRole("tab", { name: "About" }).click();
  await expect(project.getByRole("heading", { name: "Description" })).toBeVisible();
  // Photos from its posts stay together in one place and open the viewer.
  const photo = project.getByRole("region", { name: "Project updates" }).getByRole("button").first();
  await photo.click();
  await expect(page.getByRole("dialog")).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await project.getByRole("tab", { name: "Events" }).click();
  await listen(page);
  await project.getByRole("button", { name: "View Sunday Drawing Circle" }).click();
  await expect.poll(() => events(page)).toEqual(["event:drawing-circle"]);
  await healthy(page);
});

test("your own project: edit, post, share; a stored place and links stay as they are", async ({ page }) => {
  await openRefined(page, "ProjectDetail", "own");
  const project = page.locator(".project-open");
  await expect(project.locator(".action-row").getByRole("button")).toHaveCount(3);
  await expect(project.getByRole("tab")).toHaveText(["Posts", "About"]);
  await project.getByRole("tab", { name: "About" }).click();
  await expect(project.getByRole("heading", { name: "Tags" })).toBeVisible();
  await expect(project.getByText("The Open Studio")).toBeVisible();
  await expect(project.getByRole("link", { name: /Prompts of the month/ })).toHaveAttribute("rel", /noopener noreferrer/);
  await project.getByRole("button", { name: "Edit project" }).click();
  const form = page.getByRole("form", { name: "Edit project" });
  await expect(form.getByLabel("Project name")).toHaveValue("An open sketchbook");
  await form.getByRole("button", { name: "Place (optional)" }).click();
  await expect(form.getByRole("textbox", { name: "Place (optional)" })).toHaveValue("The Open Studio");
  // Who can see it is fixed once a project exists.
  await expect(form.getByRole("radio", { name: "People you’ve met" })).toBeChecked();
  await expect(form.getByRole("radio", { name: "Close friends" })).toBeDisabled();
  await page.getByRole("button", { name: "Delete project" }).click();
  await expect(page.getByRole("alertdialog", { name: "Delete this project?" })).toBeVisible();
  await healthy(page);
});

test("the form is one screen; a wrong link opens its field again", async ({ page }) => {
  await openRefined(page, "ProjectComposer");
  const form = page.getByRole("form", { name: "New project" });
  const create = page.getByRole("button", { name: "Create", exact: true });
  await expect(create).toBeDisabled();
  await form.getByLabel("Project name").fill("Community garden");
  await expect(create).toBeEnabled();
  const links = form.getByRole("button", { name: "Links (optional)" });
  await links.click();
  await form.getByLabel("Link 1", { exact: true }).fill("http://example.org");
  await links.click();
  await expect(form.getByLabel("Link 1", { exact: true })).toBeHidden();
  await create.click();
  await expect(form.getByLabel("Link 1", { exact: true })).toBeVisible();
  await expect(form.getByRole("alert")).toBeVisible();
  await form.getByRole("radio", { name: "People you’ve met" }).check();
  await form.getByRole("radio", { name: "Close friends" }).check();
  await expect(form.getByRole("radio", { name: "Close friends" })).toBeChecked();
  await healthy(page);
});

test("at watch size the opened project fits, with its button in reach", async ({ page }) => {
  await page.setViewportSize({ width: 208, height: 330 });
  await page.goto("/people?panel=project:open-sketchbook&design=refined");
  const share = page.locator(".project-open .action-row").getByRole("button", { name: "Share", exact: true });
  await expect(share).toBeVisible();
  const box = (await share.boundingBox())!;
  expect(box.x).toBeGreaterThanOrEqual(0);
  expect(box.x + box.width).toBeLessThanOrEqual(208);
  expect(await page.locator(".project-open").evaluate((node) => node.scrollWidth - node.clientWidth)).toBeLessThanOrEqual(0);
});

for (const width of [360, 390, 820]) test(`nothing is cut off at ${width} pixels`, async ({ page }) => {
  await page.setViewportSize({ width, height: 844 });
  for (const [component, variant] of [["ProjectDetail", "own"], ["ProjectComposer", "editing"], ["ProjectCard", "art"]]) {
    await openRefined(page, component, variant);
    expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth), component).toBeLessThanOrEqual(0);
    if (component === "ProjectComposer") expect(await page.locator(".bottom-sheet-content").evaluate((node) => node.scrollWidth - node.clientWidth)).toBeLessThanOrEqual(0);
  }
});

test("only the button sends the form: not Enter in a field, not opening and closing its parts", async ({ page }) => {
  await page.goto("/profile?design=refined");
  await page.getByRole("tab", { name: "Projects", exact: true }).click();
  await page.getByRole("button", { name: "Create project", exact: true }).click();
  const form = page.getByRole("form", { name: "New project" });
  await form.getByLabel("Project name").fill("Repair café");
  await form.getByLabel("Project name").press("Enter");
  for (const part of ["Links (optional)", "Tags", "Date and time (optional)", "Place (optional)"]) {
    const tool = form.getByRole("button", { name: part, exact: true });
    await tool.click();
    await expect(tool).toHaveAttribute("aria-expanded", "true");
    await form.locator(".project-form-panel:visible input").first().press("Enter");
    await tool.click();
    await expect(tool).toHaveAttribute("aria-expanded", "false");
  }
  await expect(form).toBeVisible();
  await expect(page.getByText("Project created.")).toHaveCount(0);
  await expect(page.getByRole("button", { name: /^View project Repair café/ })).toHaveCount(0);
  // Twice at once, faster than the button can be drawn as disabled: still one project.
  await form.evaluate((node: HTMLFormElement) => { node.requestSubmit(); node.requestSubmit(); });
  const card = page.getByRole("button", { name: "View project Repair café", exact: true });
  await expect(form).toHaveCount(0);
  await expect(card).toHaveCount(1);
  await page.getByRole("button", { name: "Create project", exact: true }).click();
  await form.getByLabel("Project name").fill("Tool library");
  await page.getByRole("dialog").getByRole("button", { name: "Create", exact: true }).dblclick();
  await expect(form).toHaveCount(0);
  // The second tap may land on what was below the closed sheet: count on a fresh page.
  await page.goto("/profile?design=refined");
  await page.getByRole("tab", { name: "Projects", exact: true }).click();
  await expect(card).toHaveCount(1);
  await expect(page.getByRole("button", { name: "View project Tool library", exact: true })).toHaveCount(1);
});

test("creating, opening, editing and deleting a project in the app", async ({ page }) => {
  await page.goto("/profile?design=refined");
  await page.getByRole("tab", { name: "Projects", exact: true }).click();
  await page.getByRole("button", { name: "Create project", exact: true }).click();
  await page.getByRole("form", { name: "New project" }).getByLabel("Project name").fill("Repair café");
  await page.locator("dialog").getByRole("button", { name: "Create", exact: true }).click();
  await page.getByRole("button", { name: "View project Repair café", exact: true }).click();
  await page.getByRole("button", { name: "Edit project", exact: true }).click();
  await page.getByRole("form", { name: "Edit project" }).getByLabel("Project name").fill("Repair café Kreuzberg");
  // A tap beside the form keeps the changes.
  await page.mouse.click(page.viewportSize()!.width / 2, 4);
  await expect(page.getByRole("form", { name: "Edit project" }).getByLabel("Project name")).toHaveValue("Repair café Kreuzberg");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Repair café Kreuzberg" })).toBeVisible();
  await page.getByRole("button", { name: "Edit project", exact: true }).click();
  await page.getByRole("button", { name: "Delete project", exact: true }).click();
  await page.getByRole("alertdialog").getByRole("button", { name: "Delete", exact: true }).click();
  await expect(page.getByRole("button", { name: "View project Repair café Kreuzberg", exact: true })).toHaveCount(0);
});

test("in German the info section is about the project, not about a place", async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem("socialhub-language", "de"));
  await openRefined(page, "ProjectDetail", "art");
  await expect(page.getByRole("tab", { name: "Über das Projekt", exact: true })).toBeVisible();
});

test("the AI mark lies completely inside the picture of a project's and an event's card", async ({ page }, info) => {
  for (const component of ["ProjectCard", "GatheringCard"]) {
    await openRefined(page, component, "ai");
    const mark = page.locator('.item-card-picture [data-media-badge="ai"]');
    await expect(mark).toBeVisible();
    const outer = (await page.locator(".item-card-picture").boundingBox())!, inner = (await mark.boundingBox())!;
    expect(inner.width, component).toBeGreaterThan(0);
    expect(inner.x, component).toBeGreaterThanOrEqual(outer.x);
    expect(inner.y, component).toBeGreaterThanOrEqual(outer.y);
    expect(inner.x + inner.width, component).toBeLessThanOrEqual(outer.x + outer.width);
    expect(inner.y + inner.height, component).toBeLessThanOrEqual(outer.y + outer.height);
    await page.screenshot({ path: `test-results/refined/app/ai-${component}-${info.project.name}.png` });
  }
});
