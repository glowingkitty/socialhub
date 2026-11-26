import EncryptedConnections from "./EncryptedConnections";
import ProfilePage from "#lib/pages/ProfilePage";
import type { SavedContact } from "#lib/types";

interface Props {
  contact: SavedContact;
  backLabel?: string;
  onBack: () => void;
  onEdit: () => void;
  onDelete: () => void;
}

/**
 * A saved contact's profile: the same profile page as SocialHub users (one header, one tab
 * bar), opening on About me. Kept as the context pane's entry point for contacts.
 */
export default function SocialContactDetail({ contact, backLabel = "People", onBack, onEdit, onDelete }: Props) {
  return <ProfilePage contact={contact} backLabel={backLabel} onBack={onBack} onEdit={onEdit} onDelete={onDelete} contactActions={<EncryptedConnections contact={contact} />} panel />;
}
