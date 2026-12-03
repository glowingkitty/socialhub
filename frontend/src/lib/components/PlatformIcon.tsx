import { siTelegram, siWhatsapp } from "simple-icons";
import type { ContactPlatform } from "#lib/types";
import { platformInfo } from "#lib/contact-links";
import "./PlatformIcon.css";

export type IconPlatform = ContactPlatform | "phone";

interface Props {
  platform: IconPlatform;
  /** Pixel diameter; defaults to the wireframe's 46. */
  size?: number;
}

// Figma contact-method artwork (grey circle + glyph) where the design supplies it;
// WhatsApp and Telegram glyphs come from simple-icons (CC0) in the same grey circle.
const figma: Partial<Record<IconPlatform, string>> = {
  phone: "/figma/profile-share-group49.svg",
  signal: "/figma/profile-share-group50.svg",
  instagram: "/figma/profile-share-group51.svg",
};
const glyphs: Partial<Record<IconPlatform, string>> = {
  whatsapp: siWhatsapp.path,
  telegram: siTelegram.path,
  link: "M10.6 13.4a1 1 0 0 1 0-1.4l3.5-3.5a3 3 0 1 1 4.2 4.2l-2.1 2.1a1 1 0 1 1-1.4-1.4l2.1-2.1a1 1 0 1 0-1.4-1.4L12 13.4a1 1 0 0 1-1.4 0Zm2.8-2.8a1 1 0 0 1 0 1.4L9.9 15.5a3 3 0 1 1-4.2-4.2l2.1-2.1a1 1 0 0 1 1.4 1.4l-2.1 2.1a1 1 0 1 0 1.4 1.4l3.5-3.5a1 1 0 0 1 1.4 0Z",
  text: "M5 6h14v2H5zm0 5h14v2H5zm0 5h9v2H5z",
};

/** Round, decorative platform icon; callers provide the accessible name. */
export default function PlatformIcon({ platform, size = 46 }: Props) {
  const asset = figma[platform];
  return (
    <span className="platform-icon" data-platform={platform} style={{ width: size, height: size }} aria-hidden="true">
      {asset ? (
        <img src={asset} alt="" width={size} height={size} />
      ) : (
        <svg viewBox="0 0 46 46" width={size} height={size}>
          <circle cx="23" cy="23" r="23" fill="#D9D9D9" />
          {glyphs[platform] ? (
            <path transform="translate(11 11)" d={glyphs[platform]} fill="#161616" />
          ) : platform !== "phone" && (
            <text x="23" y="23" dy=".35em" textAnchor="middle" fill="#161616" fontSize="16" fontWeight="600">
              {platformInfo[platform].monogram}
            </text>
          )}
        </svg>
      )}
    </span>
  );
}
