import { siBluesky, siMastodon, siSignal, siTelegram, siTiktok, siWhatsapp } from "simple-icons";
import type { ContactPlatform } from "#lib/types";
import { platformInfo } from "#lib/contact-links";
import "./PlatformIcon.css";

export type IconPlatform = ContactPlatform | "phone" | "email";

interface Props {
  platform: IconPlatform;
  /** Pixel diameter; defaults to the wireframe's 46. */
  size?: number;
}

// Figma contact-method artwork (grey circle + glyph) where the design supplies it;
// WhatsApp and Telegram glyphs come from simple-icons (CC0) in the same grey circle.
const figma: Partial<Record<IconPlatform, string>> = {
  phone: "/figma/profile-share-group49.svg",
  instagram: "/figma/profile-share-group51.svg",
};
const glyphs: Partial<Record<IconPlatform, string>> = {
  whatsapp: siWhatsapp.path,
  telegram: siTelegram.path,
  signal: siSignal.path,
  bluesky: siBluesky.path,
  mastodon: siMastodon.path,
  tiktok: siTiktok.path,
  linkedin: "M20.45 2H3.55C2.69 2 2 2.67 2 3.5v17c0 .83.69 1.5 1.55 1.5h16.9c.86 0 1.55-.67 1.55-1.5v-17c0-.83-.69-1.5-1.55-1.5zM7.94 18.74H4.97V9.2h2.97zM6.45 7.89a1.72 1.72 0 1 1 0-3.44 1.72 1.72 0 0 1 0 3.44zm12.3 10.85h-2.96V14.1c0-1.11-.02-2.54-1.55-2.54-1.55 0-1.79 1.21-1.79 2.46v4.72H9.49V9.2h2.84v1.3h.04c.39-.75 1.36-1.55 2.8-1.55 3 0 3.56 1.98 3.56 4.55z",
  email: "M20 4H4a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2Zm0 4-8 5-8-5V6l8 5 8-5v2Z",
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
          ) : platform !== "phone" && platform !== "email" && (
            <text x="23" y="23" dy=".35em" textAnchor="middle" fill="#161616" fontSize="16" fontWeight="600">
              {platformInfo[platform].monogram}
            </text>
          )}
        </svg>
      )}
    </span>
  );
}
