import { expect, test } from "@playwright/test";
import { ownPostOnProfile } from "../latest-own-post";
import { account, cliDevice, signUp } from "./backend";
import { proofCaptions } from "./proof";

test("publish and pin a naming poll, then vote and read results from its public link", async ({ page, browser }, info) => {
  test.setTimeout(180_000);
  const captions = proofCaptions(info);
  const author = account("gardenhost");
  const voter = account("gardenvoter");
  const voters = await browser.newContext({ recordVideo: { dir: info.outputPath("voter-recording") } });
  const visitors = await browser.newContext({ recordVideo: { dir: info.outputPath("visitor-recording") } });
  try {
    const votingPage = await voters.newPage();
    const publicPage = await visitors.newPage();
    await signUp(page, author);
    await signUp(votingPage, voter);
    const device = cliDevice();
    await device.login(author.email);
    device.run(["development-entitlement"]);
    await page.goto("/#posts");
    await page.getByRole("button", { name: "Create post", exact: true }).click();
    const composer = page.getByRole("form", { name: "Create a post" });
    await composer.getByRole("button", { name: /^Audience:/ }).click();
    await composer.getByRole("dialog", { name: "Choose audience" }).getByRole("button", { name: "Everyone", exact: true }).click();
    if (await composer.getByRole("dialog", { name: "Choose audience" }).isVisible()) {
      await composer.getByRole("dialog", { name: "Choose audience" }).getByRole("button", { name: "Done" }).click();
    }
    await composer.getByRole("button", { name: "Add", exact: true }).click();
    await page.getByRole("button", { name: "Add poll" }).click();
    const question = composer.getByRole("group", { name: "Question 1", exact: true });
    await question.getByRole("textbox", { name: "Question 1" }).fill("What should we call the neighbourhood garden?");
    await question.getByRole("textbox", { name: "Option 1" }).fill("The Harbour");
    await question.getByRole("textbox", { name: "Option 2" }).fill("The Greenhouse");
    await page.screenshot({ path: info.outputPath("questionnaire-editor.png"), scale: "css" });
    await composer.getByRole("dialog", { name: "Poll" }).getByRole("button", { name: "Done" }).click();
    captions.endStep("The author adds two options and chooses Everyone for the naming poll.");
    await composer.getByRole("button", { name: "Post", exact: true }).click();
    const latest = page.locator("#main-content [data-pinned-post]");
    await expect(latest).toContainText("What should we call the neighbourhood garden?");
    const id = (await latest.getAttribute("data-post-id"))!;
    const own = await ownPostOnProfile(page, id);
    await own.getByRole("button", { name: "Post options" }).click();
    await page.getByRole("menuitem", { name: "Pin to profile" }).click();
    await expect(page.getByText("Pinned to your profile.", { exact: true })).toBeVisible();
    await page.goto("/profile");
    await page.getByRole("tab", { name: "Posts", exact: true }).click();
    const pinned = page.getByRole("region", { name: "Pinned posts" }).locator(`[data-post-id="${id}"]`);
    await expect(pinned).toBeVisible();
    await pinned.locator('[data-post-action="share"]').click();
    const link = await pinned.getByRole("textbox", { name: "Post link" }).inputValue();
    captions.endStep("The poll is published and pinned above the other posts on the author’s profile.");
    await votingPage.goto(link);
    const poll = votingPage.getByRole("region", { name: "Post details" }).getByRole("region", { name: "Poll" });
    await poll.getByRole("radio", { name: /The Harbour/ }).check();
    await poll.getByRole("button", { name: "Submit answers" }).click();
    await expect(poll.getByRole("status")).toHaveText("Answers saved.");
    await votingPage.reload();
    await expect(poll.getByRole("radio", { name: /The Harbour 1 vote/ })).toBeChecked();
    await votingPage.screenshot({ path: info.outputPath("questionnaire-voted.png"), scale: "css" });
    await publicPage.goto(link);
    const publicPoll = publicPage.getByRole("region", { name: "Post details" }).getByRole("region", { name: "Poll" });
    await expect(publicPoll.getByText("1 vote", { exact: true })).toBeVisible();
    await expect(publicPoll.getByRole("radio")).toHaveCount(0);
    await publicPage.screenshot({ path: info.outputPath("questionnaire-public-results.png"), scale: "css" });
    captions.endStep("One account’s vote persists across reloads. A signed-out visitor sees the aggregate.");
  } finally {
    await Promise.all([voters.close(), visitors.close()]);
  }
});
