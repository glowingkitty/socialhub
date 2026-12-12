import { expect } from "@playwright/test";

export default async function (page, { caption, checkpoint }) {
  const composer = page.getByRole("form", { name: "Create a post" });
  await expect(composer.getByRole("textbox", { name: "Question 1" })).toHaveValue("What should we call the neighbourhood garden?");
  caption("The public composer supports more than one question.");
  await checkpoint("questionnaire-editor");
  await composer.getByRole("button", { name: "Add question", exact: true }).click();
  const question = composer.getByRole("group", { name: "Question 3", exact: true });
  await expect(composer.getByRole("button", { name: "Post", exact: true })).toBeDisabled();
  await question.getByRole("textbox", { name: "Question 3" }).fill("What should we plant?");
  await question.getByRole("textbox", { name: "Option 1" }).fill("Tulips");
  await question.getByRole("textbox", { name: "Option 2" }).fill("Daffodils");
  await expect(composer.getByRole("button", { name: "Post", exact: true })).toBeEnabled();

  await page.goto(new URL("/dev/preview/PostPoll?chrome=0", page.url()).href);
  const poll = page.getByRole("region", { name: "Poll" });
  await poll.getByRole("radio", { name: /The Harbour/ }).check();
  await poll.getByRole("radio", { name: /Sunday/ }).check();
  caption("Readers select one option per question and submit their answers together.");
  await poll.getByRole("button", { name: "Submit answers" }).click();
  await expect(poll.getByRole("status")).toHaveText("Answers saved.");
  await expect(poll.getByRole("radio", { name: /The Harbour 3 votes/ })).toBeChecked();
  await checkpoint("questionnaire-voted");
}
