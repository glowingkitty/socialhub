import { expect, test } from "@playwright/test";

test("a poll follows keyboard selection and saves one answer for each question", async ({ page }) => {
  await page.goto("/dev/preview/PostPoll?chrome=0");
  const poll = page.getByRole("region", { name: "Poll" });
  const button = poll.getByRole("button", { name: "Submit answers" });
  await expect(button).toBeDisabled();
  const first = poll.getByRole("radio", { name: /The Harbour/ });
  const radioWidth = await first.evaluate((input) => input.getBoundingClientRect().width);
  expect(radioWidth).toBeLessThan(32);
  await first.focus();
  await page.keyboard.press("Space");
  await expect(button).toBeDisabled();
  await poll.getByRole("radio", { name: /Sunday/ }).check();
  await button.click();
  await expect(poll.getByRole("status")).toHaveText("Answers saved.");
  await expect(poll.getByRole("radio", { name: /The Harbour 3 votes/ })).toBeChecked();
  await expect(poll.getByRole("button", { name: "Update answers" })).toBeDisabled();
});

test("a signed-out reader sees results and can retry a failed load", async ({ page }) => {
  await page.goto("/dev/preview/PostPoll?chrome=0&variant=results");
  const poll = page.getByRole("region", { name: "Poll" });
  await expect(poll.getByText("2 votes").first()).toBeVisible();
  await expect(poll.getByRole("radio")).toHaveCount(0);
  await page.goto("/dev/preview/PostPoll?chrome=0&variant=error");
  await expect(poll.getByRole("alert")).toBeVisible();
  await poll.getByRole("button", { name: "Try again" }).click();
  await expect(poll.getByRole("alert")).toBeVisible();
});

test("a questionnaire keeps its submit disabled until every question is complete", async ({ page }) => {
  await page.goto("/dev/preview/PostComposer?chrome=0&variant=questionnaire");
  const composer = page.getByRole("form", { name: "Create a post" });
  const post = composer.getByRole("button", { name: "Post", exact: true });
  await expect(post).toBeEnabled();
  await composer.getByRole("button", { name: "Add question", exact: true }).click();
  const question = composer.getByRole("group", { name: "Question 3", exact: true });
  await expect(post).toBeDisabled();
  await question.getByRole("textbox", { name: "Question 3" }).fill("What should we plant?");
  await question.getByRole("textbox", { name: "Option 1" }).fill("Tulips");
  await question.getByRole("textbox", { name: "Option 2" }).fill("Tulips");
  await expect(post).toBeDisabled();
  await question.getByRole("textbox", { name: "Option 2" }).fill("Daffodils");
  await expect(post).toBeEnabled();
  await question.getByRole("button", { name: "Remove question 3" }).click();
  await expect(question).toHaveCount(0);
});
