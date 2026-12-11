/**
 * The UI language for the server (docs/i18n.md): the core sends it with every request
 * (`Accept-Language`, so a signup code email is in this language) and stores it on the account
 * when signed in, so emails and push texts use it. Sent on start, after sign-in and whenever the
 * person chooses a language. Real-backend mode only; failures are quiet (English stays the fallback).
 *
 * Apple counterpart: apple/SocialHub/Sources/App/LanguageSync.swift
 */
import { language, onLanguageChosen } from "#lib/i18n";

type Core = (op: string, args?: object) => Promise<unknown>;

let unsubscribe: (() => void) | null = null;

export function syncLanguage(core: Core) {
  const send = (code: string) => void core("language", { language: code }).catch(() => {});
  send(language());
  unsubscribe ??= onLanguageChosen(send);
}
