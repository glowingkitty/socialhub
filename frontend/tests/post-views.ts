import { expect, type Locator, type Page } from "@playwright/test";
import { inNewLook } from "./refined";

/**
 * Posts in both designs: the same controls sit in a pill in the refined one (ViewControls.tsx), search
 * has its own row there (SearchBar.tsx) and the open post always shows its whole text.
 */
type Control = "grid" | "map" | "filter" | "search" | "options";

/** A view button of the section (`scope`: the page), or of a profile's own controls. */
export const viewControl = (scope: Page | Locator, control: Control) => "goto" in scope
  ? scope.locator(`.app-shell > .${control}-fab, .app-shell > .view-pill > .${control}-fab`)
  : scope.locator(`.${control}-fab`);

/** Another view of a profile's posts or events: refined, it is chosen in that section's filters. */
export async function profileView(controls: Locator, name: "Show grid" | "Show list" | "Show map") {
  const page = controls.page();
  if (await inNewLook(page) && await controls.getByRole("button", { name, exact: true }).count() === 0) {
    await controls.getByRole("button", { name: "Search and filter" }).click();
    await page.getByRole("dialog", { name: "Filter posts" }).getByRole("button", { name, exact: true }).click();
  } else await controls.getByRole("button", { name, exact: true }).click();
}

/** The section's search field, however it was opened. */
export const postSearch = (scope: Page | Locator) => scope.getByRole("textbox", { name: "Search posts" }).or(scope.getByRole("searchbox", { name: "Search posts" }));

/** Search the Posts section and leave the results showing. */
export async function searchPosts(page: Page, text: string) {
  if (await inNewLook(page)) {
    if (!(await postSearch(page).isVisible())) await viewControl(page, "search").click();
    await postSearch(page).fill(text);
    await postSearch(page).press("Enter");
  } else {
    await viewControl(page, "filter").click();
    await postSearch(page).fill(text);
    await page.getByRole("button", { name: "Show results" }).click();
  }
}

/** The open post's text. */
export const viewerText = (viewer: Page | Locator) => viewer.locator(".viewer-caption-preview, .viewer-text");
/** The heart of a card's Like button; `liked` is its colour then. */
export const heart = ".heart, .heart-icon";
export async function expectHeart(post: Locator, liked: boolean) {
  const icon = post.locator(heart);
  if (!(await inNewLook(post.page()))) { await expect(icon).toHaveCSS("fill", liked ? "rgb(224, 36, 94)" : "none"); return; }
  await expect(icon.locator("svg")).toHaveAttribute("fill", liked ? "currentColor" : "none");
  if (liked) await expect.poll(() => icon.evaluate((node) => {
    const probe = document.createElement("i");
    probe.style.color = "var(--accent)";
    node.append(probe);
    const same = getComputedStyle(probe).color === getComputedStyle(node).color;
    probe.remove();
    return same;
  })).toBe(true);
}

/** The next or previous post in the viewer. On a phone the refined design shows these buttons to the keyboard only. */
export const step = (button: Locator) => button.press("Enter");

/** The page's side margins: 16px in the refined design, 14px before. */
export const pageMargin = async (page: Page) => (await inNewLook(page)) ? 16 : 14;
