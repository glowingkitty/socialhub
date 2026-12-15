import { useState } from "react";
import Modal from "#lib/Modal";
import { generatedAvatarSrc } from "#lib/generated-avatar";
import { t } from "#lib/i18n";
import PersonIcon from "./PersonIcon";
import "./InviteSheet.css";

export type InvitePromptState = { step: "loading" } | { step: "consent"; name?: string; photo?: string } | { step: "connected" } | { step: "error"; message: string };

interface Props {
  fingerprint: string;
  signedIn: boolean;
  state: InvitePromptState;
  connecting: boolean;
  close: () => void;
  connect: () => void;
  openAccount?: (tab: "signup" | "login") => void;
}

export default function InvitePrompt({ fingerprint, signedIn, state, connecting, close, connect, openAccount }: Props) {
  const photo = state.step === "consent" ? state.photo : undefined;
  const [failedPhoto, setFailedPhoto] = useState<string>();
  return (
    <Modal className="modal invite-sheet" aria-labelledby="invite-sheet-title" onClose={close} data-component="InviteSheet">
      <button type="button" className="close" aria-label={t("invites.a11yClose")} disabled={connecting} onClick={close} data-component="InviteSheet">×</button>
      <span className="invite-avatar" aria-hidden="true" data-component="InviteSheet">
        {photo && photo !== failedPhoto ? <img src={photo} alt="" onError={() => setFailedPhoto(photo)} />
          : fingerprint ? <img src={generatedAvatarSrc(fingerprint)} alt="" /> : <PersonIcon />}
      </span>
      {!signedIn ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{t("invites.invited")}</h2>
          <p data-component="InviteSheet">{t("invites.signUp")}</p>
          {openAccount ? (
            <>
              <button type="button" className="button primary" onClick={() => openAccount("signup")} data-component="InviteSheet">{t("invites.signUpButton")}</button>
              <button type="button" className="button outline" onClick={() => openAccount("login")} data-component="InviteSheet">{t("invites.logIn")}</button>
            </>
          ) : (
            <button type="button" className="button outline" onClick={close} data-component="InviteSheet">{t("common.close")}</button>
          )}
        </>
      ) : state.step === "error" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{t("invites.title")}</h2>
          <p role="alert" data-component="InviteSheet">{state.message}</p>
          <button type="button" className="button outline" onClick={close} data-component="InviteSheet">{t("common.close")}</button>
        </>
      ) : state.step === "consent" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{state.name ? t("invites.namedConsent", { name: state.name }) : t("invites.invited")}</h2>
          <p data-component="InviteSheet">{state.name ? t("invites.consentNamed", { name: state.name }) : t("invites.consent")}</p>
          <button type="button" className="button primary" disabled={connecting} onClick={connect} data-component="InviteSheet">{t("invites.connect")}</button>
          <button type="button" className="button outline" disabled={connecting} onClick={close} data-component="InviteSheet">{t("invites.decline")}</button>
        </>
      ) : state.step === "loading" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{t("invites.invited")}</h2>
          <p role="status" data-component="InviteSheet">{t("invites.checking")}</p>
        </>
      ) : (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{t("invites.connectedTitle")}</h2>
          <p data-component="InviteSheet">{t("invites.connected")}</p>
          <button type="button" className="button primary" onClick={close} data-component="InviteSheet">{t("common.done")}</button>
        </>
      )}
    </Modal>
  );
}
