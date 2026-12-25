import { chooseAudience, expectAudience } from "../post-composer";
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
    await chooseAudience(first.getByRole("form", { name: "Create a post" }), "Close friends");

    const other = await laptop.newPage();
    await logIn(other, person, code);
    await other.goto("/#posts");
    await expectAudience(other.getByRole("form", { name: "Create a post" }), "Close friends", { timeout: 20_000 });

    // The first device now chooses Everyone. The other one learns that late, while a post is being
    // written there for close friends: its audience never grows by itself.
    const saved = first.waitForResponse((response) => /\/records/.test(response.url()) && response.request().method() !== "GET");
    await chooseAudience(first.getByRole("form", { name: "Create a post" }), "Everyone");
    expect((await saved).ok()).toBe(true);
    let release = () => {};
    const held = new Promise<void>((resolve) => { release = resolve; });
    let answered = 0;
    await laptop.route(/\/records\?purpose=preferences/, async (route) => {
      await held;
      await route.continue();
    });
    laptop.on("response", (response) => { if (/\/records\?purpose=preferences/.test(response.url())) answered++; });
    await other.reload();
    const box = other.getByRole("form", { name: "Create a post" });
    await expectAudience(box, "Close friends", { timeout: 20_000 });
    await box.getByRole("textbox", { name: "Your post" }).fill("Dinner at mine on Sunday?");
    release();
    await expect.poll(() => answered, { timeout: 20_000 }).toBeGreaterThan(0);
    await other.waitForTimeout(1500); // Nothing may change once the answer is here.
    await expectAudience(box, "Close friends");
    // An empty box takes it over.
    await box.getByRole("textbox", { name: "Your post" }).fill("");
    await other.waitForTimeout(1500); // The empty draft is cleared.
    await other.reload();
    await expectAudience(other.getByRole("form", { name: "Create a post" }), "Everyone", { timeout: 20_000 });
  } finally {
    await phone.close();
    await laptop.close();
  }
});
