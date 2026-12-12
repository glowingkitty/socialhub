import Modal from "#lib/Modal";
import { useStore } from "#lib/store";
import { acceptLocalProfile, dismissLocalProfile, localProfile } from "#lib/local-profile";
import { useGuestAccount } from "#lib/backend/guest";
import LocalProfileForm from "./LocalProfileForm";

/** The name and consent sheet, opened by `requireLocalProfile`. */
export default function LocalProfileSheet() {
  useStore();
  const openAccount = useGuestAccount();
  const prompt = localProfile.prompt;
  if (!prompt) return null;
  return (
    <Modal className="local-profile-sheet" aria-labelledby="local-profile-title" onClose={dismissLocalProfile}>
      <LocalProfileForm reason={prompt.reason} renewal={prompt.renewal} initialName={localProfile.name}
        onAccept={acceptLocalProfile} onCancel={dismissLocalProfile}
        onLogIn={openAccount && prompt.reason === "profile" ? () => openAccount("login", { fromProfile: true }) : undefined} />
    </Modal>
  );
}
