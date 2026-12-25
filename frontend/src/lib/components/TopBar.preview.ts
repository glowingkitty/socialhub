import { me } from "#lib/fixtures";
import { avatarSrc } from "#lib/media";

const press = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

export const layout = "fill";
export default { onMenu: press("menu"), onShare: press("share"), onProfile: press("profile"), avatar: avatarSrc(me) };
export const variants = {
  back: { onMenu: undefined, back: { label: "People", onBack: press("back") } },
  ownProfile: { ownProfile: true },
  noPhoto: { avatar: undefined },
};
