import { expect, test } from "@playwright/test";
import { account, enrollAuthenticator, logIn, signUp } from "./backend";

test("the last post audience is available on another signed-in device", async ({ browser }) => {
  const person = account("post-audience");
  const phone = await browser.newContext();
  const laptop = await browser.newContext();
  try {
    const first = await phone.newPage();
    await signUp(first, person);
    const code = await enrollAuthenticator(first);
    await first.goto("/#posts");
    const audience = first.getByRole("form", { name: "Create a post" }).getByRole("button", { name: /^Audience:/ });
    await audience.click();
    const sheet = first.getByRole("dialog", { name: "Choose audience" });
    await sheet.getByRole("button", { name: "Close friends", exact: true }).click();
    await expect(audience).toHaveAccessibleName(/Close friends/);

    const other = await laptop.newPage();
    await logIn(other, person, code);
    await other.goto("/#posts");
    await expect(other.getByRole("form", { name: "Create a post" }).getByRole("button", { name: /^Audience:/ }))
      .toHaveAccessibleName(/Close friends/, { timeout: 20_000 });
  } finally {
    await phone.close();
    await laptop.close();
  }
});
