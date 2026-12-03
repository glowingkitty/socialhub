import { expect } from "@playwright/test";
import { scanProfile } from "./social-profile-qr.mjs";

export default async function steps(page, context) {
  await scanProfile(page, context, {
    platform: "Mastodon", raw: "https://social.example.org/@robin",
    label: "@robin@social.example.org", href: "https://social.example.org/@robin",
  });
  const contact = page.getByRole("region", { name: "Ways to reach Robin" });
  await contact.getByRole("button", { name: "Add a way to reach Robin" }).click();
  await contact.getByRole("combobox", { name: "Type" }).selectOption("bluesky");
  await contact.getByRole("textbox", { name: "Bluesky" }).pressSequentially("@robin.bsky.social", { delay: 35 });
  context.caption("Add a Bluesky handle in the same private contact.");
  await contact.getByRole("button", { name: "Save", exact: true }).click();
  await expect(contact.getByRole("link", { name: "Open Bluesky @robin.bsky.social" }))
    .toHaveAttribute("href", "https://bsky.app/profile/robin.bsky.social");
  await context.checkpoint("both-profiles-saved");
}
