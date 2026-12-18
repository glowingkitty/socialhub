import { siBluesky, siMastodon, siSignal, siTelegram, siTiktok, siWhatsapp } from "simple-icons";
import type { ContactPlatform } from "#lib/types";
import { platformInfo } from "#lib/contact-links";
import "./PlatformIcon.css";
import { t, type PlainMessageKey } from "#lib/i18n";

/**
 * The link parser's (lib/contact-links.ts) fixed labels, notes and typing errors are canonical
 * English (labels and notes are saved with the account and match the Apple kit); `linkText`
 * shows them in the UI language. Handles, numbers, host names and other values pass through
 * unchanged.
 */
const LINK_TEXT: Record<string, PlainMessageKey> = {
  "Bluesky profile": "addContact.linkBlueskyProfile", // i18n-ignore
  "Instagram app link": "addContact.linkInstagramApp", // i18n-ignore
  "Instagram link": "addContact.linkInstagram", // i18n-ignore
  "Instagram share link": "addContact.linkInstagramShare", // i18n-ignore
  "WhatsApp app link": "addContact.linkWhatsappApp", // i18n-ignore
  "Group invite": "addContact.linkGroupInvite", // i18n-ignore
  "Opaque QR code": "addContact.linkOpaqueQr", // i18n-ignore
  "Business message link": "addContact.linkBusiness", // i18n-ignore
  "Channel": "addContact.linkChannel", // i18n-ignore
  "WhatsApp link": "addContact.linkWhatsapp", // i18n-ignore
  "Group link": "addContact.linkGroup", // i18n-ignore
  "Username link": "addContact.linkUsername", // i18n-ignore
  "Signal link": "addContact.linkSignal", // i18n-ignore
  "Invite link": "addContact.linkInvite", // i18n-ignore
  "Temporary profile link": "addContact.linkTemporaryProfile", // i18n-ignore
  "Telegram app link": "addContact.linkTelegramApp", // i18n-ignore
  "Telegram link": "addContact.linkTelegram", // i18n-ignore
  "This app-only link can't be opened from the browser.": "addContact.noteAppOnly", // i18n-ignore
  "Group chat invite, not a person.": "addContact.noteGroupChatInvite", // i18n-ignore
  "Opaque share link: it doesn't reveal the username.": "addContact.noteOpaqueShare", // i18n-ignore
  "Links to a post, not a profile.": "addContact.notePost", // i18n-ignore
  "Group invite, not a person.": "addContact.noteGroupInvite", // i18n-ignore
  "Contains no phone number. It stops working if they reset their WhatsApp QR code.": "addContact.noteWhatsappQr", // i18n-ignore
  "Opaque business link: no phone number.": "addContact.noteBusiness", // i18n-ignore
  "Links to a channel, not a person.": "addContact.noteChannel", // i18n-ignore
  "Group link, not a person.": "addContact.noteGroupLink", // i18n-ignore
  "Doesn't match Signal's https://signal.me/#… link format, so it's saved as a plain link.": "addContact.noteSignalFormat", // i18n-ignore
  "Encrypted username link: it doesn't reveal the username or phone number. It stops working if they reset it.": "addContact.noteSignalUsername", // i18n-ignore
  "Opaque Signal link.": "addContact.noteSignalOpaque", // i18n-ignore
  "Group or channel invite, not a person.": "addContact.noteTelegramInvite", // i18n-ignore
  "Temporary link: Telegram lets it expire, and it doesn't reveal the username.": "addContact.noteTelegramTemporary", // i18n-ignore
  "Links to a message; saved as its sender's or channel's username.": "addContact.noteTelegramMessage", // i18n-ignore
  "Very long text; saved as plain text.": "addContact.noteLongText", // i18n-ignore
  "Signal has no public link for a typed username; search it in Signal.": "addContact.noteSignalTyped", // i18n-ignore
  "Type a username or phone number.": "addContact.typedEmpty", // i18n-ignore
  "Enter a Bluesky handle or profile link, e.g. @name.bsky.social.": "addContact.typedBluesky", // i18n-ignore
  "Enter a Mastodon address or profile link, e.g. @name@mastodon.social.": "addContact.typedMastodon", // i18n-ignore
  "Instagram usernames use letters, numbers, dots and underscores (max 30).": "addContact.typedInstagram", // i18n-ignore
  "Telegram usernames start with a letter and have 4–32 letters, numbers or underscores.": "addContact.typedTelegram", // i18n-ignore
  "Type the WhatsApp number with its country code, e.g. +49 151 2345678.": "addContact.typedWhatsapp", // i18n-ignore
  "Signal usernames look like name.42, or type a phone number with its country code.": "addContact.typedSignal", // i18n-ignore
};
/** A saved account's label or note in the UI language (values such as handles stay as they are). */
export function linkText(text: string): string;
export function linkText(text: string | undefined): string | undefined;
export function linkText(text: string | undefined): string | undefined {
  if (!text) return text;
  const key = LINK_TEXT[text];
  if (key) return t(key);
  const unsupported = /^Unsupported ([a-z0-9+.-]+): link; saved as text, not as a link\.$/i.exec(text); // i18n-ignore
  return unsupported ? t("addContact.noteUnsupported", { scheme: unsupported[1] }) : text;
}

/** A platform's display name: brand names as they are, "Link" and "Text" in the UI language. */
export function platformName(platform: ContactPlatform): string {
  return platform === "link" ? t("addContact.platformLink") : platform === "text" ? t("addContact.platformText") : platformInfo[platform].name;
}


export type IconPlatform = ContactPlatform | "phone" | "email" | "sms";

interface Props {
  platform: IconPlatform;
  /** Pixel diameter; defaults to the wireframe's 46. */
  size?: number;
  /** "accent": a monochrome glyph in the accent colour (the tinted tiles), no grey circle. */
  tone?: "accent";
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
  sms: "M3 4h18a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H7l-4 3v-3a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Zm3 5v2h12V9Zm0 4v2h8v-2Z", // i18n-ignore: SVG path
  email: "M20 4H4a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2Zm0 4-8 5-8-5V6l8 5 8-5v2Z",
  link: "M10.6 13.4a1 1 0 0 1 0-1.4l3.5-3.5a3 3 0 1 1 4.2 4.2l-2.1 2.1a1 1 0 1 1-1.4-1.4l2.1-2.1a1 1 0 1 0-1.4-1.4L12 13.4a1 1 0 0 1-1.4 0Zm2.8-2.8a1 1 0 0 1 0 1.4L9.9 15.5a3 3 0 1 1-4.2-4.2l2.1-2.1a1 1 0 0 1 1.4 1.4l-2.1 2.1a1 1 0 1 0 1.4 1.4l3.5-3.5a1 1 0 0 1 1.4 0Z",
  text: "M5 6h14v2H5zm0 5h14v2H5zm0 5h9v2H5z",
};

// Original line glyphs (24 grid) where no brand glyph is licensed in: phone, Instagram (camera).
const accentGlyphs: Partial<Record<IconPlatform, string>> = {
  ...glyphs,
  phone: "M6.6 3h2.9l1.4 4-1.9 1.4a11 11 0 0 0 5.6 5.6l1.4-1.9 4 1.4v2.9a2 2 0 0 1-2 2A15.5 15.5 0 0 1 4.6 5a2 2 0 0 1 2-2Z",
  instagram: "M7 3h10a4 4 0 0 1 4 4v10a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4V7a4 4 0 0 1 4-4Zm0 2a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2Zm5 2.5a4.5 4.5 0 1 1 0 9 4.5 4.5 0 0 1 0-9Zm0 2a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5Zm5.2-3.2a1.1 1.1 0 1 1 0 2.2 1.1 1.1 0 0 1 0-2.2Z",
};

/** Round, decorative platform icon; callers provide the accessible name. */
export default function PlatformIcon({ platform, size = 46, tone }: Props) {
  if (tone === "accent") {
    const path = accentGlyphs[platform];
    return (
      <span className="platform-icon accent" data-platform={platform} style={{ width: size, height: size }} aria-hidden="true">
        <svg viewBox="0 0 24 24" width={size} height={size} fill="currentColor">
          {path ? <path d={path} fillRule="evenodd" /> : (
            <text x="12" y="12" dy=".35em" textAnchor="middle" fontSize="11" fontWeight="700">{platformInfo[platform as ContactPlatform]?.monogram}</text>
          )}
        </svg>
      </span>
    );
  }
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
          ) : platform !== "phone" && platform !== "email" && platform !== "sms" && (
            <text x="23" y="23" dy=".35em" textAnchor="middle" fill="#161616" fontSize="16" fontWeight="600">
              {platformInfo[platform].monogram}
            </text>
          )}
        </svg>
      )}
    </span>
  );
}
