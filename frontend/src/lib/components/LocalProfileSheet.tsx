import Modal from "#lib/Modal";
import { useStore } from "#lib/store";
import { acceptLocalProfile, dismissLocalProfile, localProfile } from "#lib/local-profile";
import LocalProfileForm from "./LocalProfileForm";

/** The username and consent sheet, opened by `requireLocalProfile`. */
export default function LocalProfileSheet() {
  useStore();
  const prompt = localProfile.prompt;
  if (!prompt) return null;
  return (
    <Modal className="local-profile-sheet" aria-labelledby="local-profile-title" onClose={dismissLocalProfile}>
      <LocalProfileForm reason={prompt.reason} renewal={prompt.renewal} initialName={localProfile.username}
        onAccept={(name) => acceptLocalProfile(name)} onCancel={dismissLocalProfile} />
    </Modal>
  );
}
