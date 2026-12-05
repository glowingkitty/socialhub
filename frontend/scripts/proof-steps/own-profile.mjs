// Proof steps for your own profile edited in place (owner request, 5 Dec 2026; used by
// proof-capture.mjs, start at --hash people): no Edit profile button, About me fields edited in
// place with "Saved", the one audience switch (people you've met / everyone) with ways to reach
// you on both, a story prompt card, then the Events and Projects tabs with the shared +.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  await page.goto(new URL("/profile", page.url()).href);
  caption("Your profile: no Edit profile button; tap your name or any field to edit it");
  await pause(page, 1600);
  await checkpoint?.("header");

  await page.getByRole("tab", { name: "About me", exact: true }).click();
  const about = page.getByTestId("about-private");
  await about.scrollIntoViewIfNeeded();
  await about.getByRole("button").first().click();
  await about.getByRole("textbox").fill("");
  await about.getByRole("textbox").pressSequentially("Sourdough on Sundays, bikes all week. Ask me for a starter!", { delay: 25 });
  await about.getByRole("button", { name: /^Save/ }).click();
  caption("A little about me, for people you've met (end-to-end encrypted): saved in place");
  await pause(page, 1600);
  await checkpoint?.("about-saved");

  const ways = page.getByRole("region", { name: "Shared with people who scan your QR" });
  await ways.scrollIntoViewIfNeeded();
  await ways.getByRole("button", { name: "Add a way to reach you" }).click();
  await ways.getByRole("combobox", { name: "Type" }).selectOption("whatsapp");
  await ways.getByRole("textbox", { name: "WhatsApp" }).pressSequentially("+49 151 2345678", { delay: 40 });
  await ways.getByRole("button", { name: "Save" }).click();
  caption("Ways to reach me: always at the top, + adds one for people you’ve met");
  await pause(page, 1600);
  await checkpoint?.("ways-to-reach");

  await page.getByTestId("about-audience-public").click();
  await page.getByTestId("about-audience").scrollIntoViewIfNeeded();
  caption("One switch: the Everyone version shows only what everyone sees");
  await pause(page, 1800);
  await checkpoint?.("everyone");
  await ways.getByRole("button", { name: "Add a way to reach you" }).click();
  await ways.getByRole("combobox", { name: "Type" }).selectOption("telegram");
  await ways.getByRole("textbox", { name: "Telegram" }).pressSequentially("demo_me", { delay: 40 });
  await ways.getByRole("button", { name: "Save" }).click();
  caption("+ on Everyone adds a public link (or shows one you already have)");
  await pause(page, 1600);
  await page.getByTestId("about-audience-met").click();
  await page.getByTestId("about-audience").scrollIntoViewIfNeeded();
  caption("Back to People you’ve met: everything, the public one marked with a globe");
  await pause(page, 1800);

  const story = page.getByRole("region", { name: "My story" });
  await story.scrollIntoViewIfNeeded();
  await story.getByRole("button", { name: "+ Prompt" }).click();
  const form = story.getByRole("group", { name: "Add a prompt" });
  await form.getByRole("button").first().click();
  await form.getByRole("textbox").pressSequentially("fixing old bikes with friends on a sunny afternoon.", { delay: 25 });
  await form.getByRole("button", { name: "Save", exact: true }).click();
  caption("My story: prompt cards, a project and photo posts in one order");
  await pause(page, 1800);
  await checkpoint?.("story");

  await page.getByRole("tab", { name: "Events", exact: true }).click();
  caption("Events and Projects use the same floating + as People");
  await pause(page, 1400);
  await page.getByRole("tab", { name: "Projects", exact: true }).click();
  await pause(page, 1400);
  await checkpoint?.("projects-tab");
}
