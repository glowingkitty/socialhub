/**
 * A small line while this device is offline (docs/specs/offline.md): in a chat "You're offline ·
 * showing messages as of 02:31", in Posts, Events and Spaces "You're offline · this may be out of
 * date". It goes when the network is back. Wording: lib/offline-copy.ts.
 *
 * Apple counterpart: apple/SocialHub/Sources/Shell/OfflineBanner.swift
 */
import "./OfflineBanner.css";

export interface OfflineBannerProps {
  text: string;
}

export function OfflineBanner({ text }: OfflineBannerProps) {
  return (
    <div className="offline-banner" role="status" data-testid="offline-banner">
      <svg className="offline-banner__icon" viewBox="0 0 24 24" width="14" height="14" aria-hidden="true">
        <path d="M2 8.5a15 15 0 0 1 20 0M5.5 12a10 10 0 0 1 13 0M9 15.5a5 5 0 0 1 6 0" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
        <circle cx="12" cy="19" r="1.4" fill="currentColor" />
        <path d="M3 3l18 18" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
      </svg>
      <span>{text}</span>
    </div>
  );
}
