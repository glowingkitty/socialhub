export default async function (page, { checkpoint, caption }) {
  // Synthetic Photon result, passed through the real search result and composer.
  await page.route("https://photon.komoot.io/**", (route) => route.fulfill({ json: {
    features: [{
      properties: {
        name: "Canal Repair Café", osm_type: "N", osm_id: 42, osm_value: "cafe",
        street: "Musterstraße", housenumber: "12", postcode: "10115", city: "Berlin",
      },
      geometry: { coordinates: [13.3849, 52.5321] },
    }],
  } }));
  await page.route("https://tile.openstreetmap.org/**", (route) => route.abort());
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const prompt = page.getByRole("button", { name: "Not now", exact: true });
  if (await prompt.isVisible()) await prompt.click();
  await page.locator(".composer-action-toggle").click();
  caption("Open the place picker from the chat composer.");
  await page.getByRole("button", { name: "Share a place", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Share a place", exact: true });
  await sheet.getByRole("textbox").fill("Canal Repair");
  await sheet.getByRole("button", { name: /^Canal Repair Café/ }).click();
  caption("Choose a place from the search results and share it.");
  await sheet.getByRole("button", { name: "Share", exact: true }).click();
  const card = page.getByRole("log", { name: "Messages" }).locator(".chat-place-card").last();
  await card.getByText("10115 Berlin", { exact: true }).waitFor();
  await card.getByRole("link", { name: "Google Maps" }).waitFor();
  await card.evaluate(async (element) => {
    const bubble = element.closest(".bubble");
    if (bubble) await Promise.all(bubble.getAnimations().map((animation) => animation.finished));
  });
  caption("The chat bubble shows the full address and two map links.");
  await checkpoint("shared-place");
}
