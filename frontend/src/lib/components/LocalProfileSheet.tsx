import { useState } from "react";
import Modal from "#lib/Modal";
import { useStore } from "#lib/store";
import { notify } from "#lib/demo";
import { t } from "#lib/i18n";
import { lockdownState, setLockdown } from "#lib/lockdown";
import { acceptLocalProfile, dismissLocalProfile, localProfile } from "#lib/local-profile";
import { REFINED } from "#lib/refined";
import { useGuestAccount } from "#lib/backend/guest";
import IntroduceYourselfSheet from "./IntroduceYourselfSheet";
import LocalProfileForm from "./LocalProfileForm";
import LockdownSheet from "./LockdownSheet";

/** The name and consent sheet, opened by `requireLocalProfile`. */
export default function LocalProfileSheet() {
  useStore();
  const openAccount = useGuestAccount();
  const [lockdown, setLockdownOpen] = useState(false);
  const prompt = localProfile.prompt;
  if (!prompt) return null;
  // The first message or call to someone just scanned: the shared sheet (owner, 1 Jan 2027).
  if (REFINED && prompt.to && !prompt.renewal) return <>
    <IntroduceYourselfSheet action={t(prompt.to.action === "call" ? "profile.introduceCall" : "profile.introduceSendTo", { name: prompt.to.name.trim().split(/\s+/)[0] })} actionIcon={prompt.to.action === "call" ? "phone" : "send"}
      initialName={localProfile.name} lockdown={lockdownState.on} onLockdown={() => setLockdownOpen(true)} onClose={dismissLocalProfile}
      onSubmit={({ name, picture }) => acceptLocalProfile(name, new Date(), picture)} />
    {lockdown ? <LockdownSheet mode="on" onClose={() => setLockdownOpen(false)}
      onConfirm={(places) => void setLockdown(true, places).then(() => setLockdownOpen(false), () => notify(t("privacy.lockdownSaveFailed")))} /> : null}
  </>;
  return (
    <Modal className="local-profile-sheet" aria-labelledby="local-profile-title" onClose={dismissLocalProfile}>
      <LocalProfileForm reason={prompt.reason} renewal={prompt.renewal} initialName={localProfile.name}
        onAccept={(name) => acceptLocalProfile(name)} onCancel={dismissLocalProfile}
        onLogIn={openAccount && prompt.reason === "profile" ? () => openAccount("login", { fromProfile: true }) : undefined} />
    </Modal>
  );
}
