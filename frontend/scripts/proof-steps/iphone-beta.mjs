export default async function (page, { checkpoint, caption }) {
  const link = page.getByRole("link", { name: /SocialHub Preview/ });
  await link.waitFor();
  if (await link.getAttribute("href") !== "https://testflight.apple.com/join/fhNxjpA7") {
    throw new Error("Wrong TestFlight invitation.");
  }
  await link.focus();
  caption("Find the SocialHub Preview invitation on the People landing screen.");
  await checkpoint("beta-link");
}
