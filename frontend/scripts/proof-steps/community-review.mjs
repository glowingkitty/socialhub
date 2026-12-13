export default async function communityReview(page, { caption, checkpoint }) {
  const selector = page.getByRole("group", { name: "Content moderation" });
  await selector.getByRole("radio", { name: "On-device only" }).waitFor();
  if (!await selector.getByRole("radio", { name: "On-device only" }).isChecked()) throw new Error("On-device review should be selected");
  caption("On-device review is the default.");
  await checkpoint("local");
  await new Promise(resolve => setTimeout(resolve, 1250));
  await selector.getByRole("radio", { name: "Off", exact: true }).check();
  await selector.getByText("Harmful media may appear", { exact: false }).waitFor();
  caption("Turning community checks off leaves an explicit warning.");
  await checkpoint("off");
  await new Promise(resolve => setTimeout(resolve, 1250));
  await selector.getByRole("radio", { name: "Cloud review" }).check();
  await selector.getByRole("radio", { name: "Images and text posts" }).check();
  await selector.getByRole("textbox", { name: "Rules for cloud review" }).fill("Keep posts relevant to the workshop.");
  if (await selector.getByRole("button", { name: "Save" }).isEnabled()) throw new Error("The cloud notice requires acknowledgment");
  await selector.getByRole("checkbox", { name: "I understand and accept cloud review" }).check();
  if (!await selector.getByRole("button", { name: "Save" }).isEnabled()) throw new Error("The accepted policy should be savable");
  caption("Cloud review shows its privacy impact and requires acknowledgment before saving.");
  await checkpoint("cloud");
  await new Promise(resolve => setTimeout(resolve, 2300));
}
