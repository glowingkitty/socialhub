/**
 * Settings → Privacy and security → Your profile link (docs/specs/profile-links.md). Anyone with
 * the link can message you, also without an account. Reset gives a new code: links shared before
 * stop working at once; chats that already started stay (block someone to stop them).
 * Apple: `ProfileLinkSettingsView.swift`.
 */
import { useState } from "react";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { useStore } from "#lib/store";
import { t, useLanguage } from "#lib/i18n";
import "./MessageRequestSettings.css";

export default function ProfileLinkSettings() {
  useStore();
  useLanguage();
  const links = backend().profileLinks;
  const [confirming, setConfirming] = useState(false);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  if (!links?.available()) return null;
  async function copy() {
    setStatus("");
    try {
      await navigator.clipboard.writeText(await links!.own());
      setStatus(t("profile.linkCopied"));
    } catch (error) {
      setStatus(friendlyError(error, t("profile.profileLinkCopyFailed")));
    }
  }
  async function reset() {
    setBusy(true);
    setStatus("");
    try {
      await links!.own(true);
      setConfirming(false);
      setStatus(t("profile.resetDone"));
    } catch (error) {
      setConfirming(false);
      setStatus(friendlyError(error, t("profile.resetFailed")));
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="message-request-settings" role="group" aria-labelledby="profile-link-settings-title" data-component="ProfileLinkSettings">
      <h3 id="profile-link-settings-title">{t("profile.linkSettingsTitle")}</h3>
      <p className="note">
        {t("profile.linkSettingsNote")}
      </p>
      <div className="profile-link-actions">
        <button type="button" className="button outline" onClick={() => void copy()}>{t("profile.copyLink")}</button>
        <button type="button" className="button outline" onClick={() => setConfirming(true)}>{t("profile.resetLink")}</button>
      </div>
      <p className="status" role="status">{status}</p>
      {confirming ? (
        <Modal aria-labelledby="profile-link-reset-title" onClose={() => setConfirming(false)} className="modal profile-link-reset-sheet" data-component="ProfileLinkSettings">
          <h2 id="profile-link-reset-title">{t("profile.resetTitle")}</h2>
          <p>{t("profile.resetBody")}</p>
          <button type="button" className="button primary" disabled={busy} onClick={() => void reset()}>{busy ? t("profile.resetting") : t("profile.resetLink")}</button>
          <button type="button" className="button outline" onClick={() => setConfirming(false)}>{t("common.cancel")}</button>
        </Modal>
      ) : null}
    </div>
  );
}
