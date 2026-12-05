import { useStore } from "#lib/store";
import { ownPictureLegacy } from "#lib/profile-picture-sizes";
import { LEGACY_PICTURE_TEXT } from "#lib/profile-images";
import "./LegacyPicturePrompt.css";

/**
 * Own profile only (docs/specs/profile-images.md "Sizes"): one gentle line when an own picture
 * was saved before the three sizes, with Replace opening the picture sheet. Renders nothing
 * otherwise (demo build, guests, pictures in three sizes).
 *
 * Apple counterpart: LegacyPicturePrompt in apple/SocialHub/Sources/Features/Profile/ProfileImageViews.swift.
 */
export default function LegacyPicturePrompt({ onReplace }: { onReplace: () => void }) {
  useStore();
  if (!ownPictureLegacy()) return null;
  return (
    <p className="legacy-picture-prompt" role="note" data-component="LegacyPicturePrompt">
      <span>{LEGACY_PICTURE_TEXT}</span>
      <button type="button" className="button outline" onClick={onReplace}>Replace</button>
    </p>
  );
}
