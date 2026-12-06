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
import "./MessageRequestSettings.css";

export default function ProfileLinkSettings() {
  useStore();
  const links = backend().profileLinks;
  const [confirming, setConfirming] = useState(false);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  if (!links?.available()) return null;
  async function copy() {
    setStatus("");
    try {
      await navigator.clipboard.writeText(await links!.own());
      setStatus("Profile link copied.");
    } catch (error) {
      setStatus(friendlyError(error, "Couldn’t copy your profile link. Try again."));
    }
  }
  async function reset() {
    setBusy(true);
    setStatus("");
    try {
      await links!.own(true);
      setConfirming(false);
      setStatus("Profile link reset. Links you shared before no longer work.");
    } catch (error) {
      setConfirming(false);
      setStatus(friendlyError(error, "Couldn’t reset your profile link. Try again."));
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="message-request-settings" role="group" aria-labelledby="profile-link-settings-title" data-component="ProfileLinkSettings">
      <h3 id="profile-link-settings-title">Your profile link</h3>
      <p className="note">
        Anyone you send it to can open your public profile and message you, also without an account.
        It doesn’t expire. Reset it if it reached people it shouldn’t have.
      </p>
      <div className="profile-link-actions">
        <button type="button" className="button outline" onClick={() => void copy()}>Copy link</button>
        <button type="button" className="button outline" onClick={() => setConfirming(true)}>Reset link</button>
      </div>
      <p className="status" role="status">{status}</p>
      {confirming ? (
        <Modal aria-labelledby="profile-link-reset-title" onClose={() => setConfirming(false)} className="modal profile-link-reset-sheet" data-component="ProfileLinkSettings">
          <h2 id="profile-link-reset-title">Reset your profile link?</h2>
          <p>Links you shared before stop working right away. Chats that already started stay; block someone to stop them.</p>
          <button type="button" className="button primary" disabled={busy} onClick={() => void reset()}>{busy ? "Resetting…" : "Reset link"}</button>
          <button type="button" className="button outline" onClick={() => setConfirming(false)}>Cancel</button>
        </Modal>
      ) : null}
    </div>
  );
}
