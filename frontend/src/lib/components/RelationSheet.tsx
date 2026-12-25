import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import { usePictureTint } from "#lib/picture-tint";
import BottomSheet from "./BottomSheet";
import Lucide, { type LucideName } from "./Lucide";
import type { Relation } from "./ProfileHeader";
import "./RelationSheet.css";

export interface RelationAction { icon: LucideName; label: string; onSelect: () => void }
interface Props {
  /** First name. */
  name: string;
  photo?: string;
  portrait: ReactNode;
  relation: Relation;
  onRelation: (relation: Relation) => void;
  /** Quiet actions below: remove, report, share… */
  actions: RelationAction[];
  onClose: () => void;
}
const CHOICES: { id: Relation; icon: LucideName; label: () => string }[] = [
  { id: "close-friend", icon: "heart", label: () => t("profile.relationClose") },
  { id: "met", icon: "users", label: () => t("profile.relationMet") },
];

/** "How do you know Lena?" (docs/ui/refined, `PopPhRel4`): one tap chooses and closes. */
export default function RelationSheet({ name, photo, portrait, relation, onRelation, actions, onClose }: Props) {
  const tint = usePictureTint(photo);
  return <BottomSheet className="relation-sheet" heading={t("people.knowTitle", { name })} tint={tint} picture={<span className="relation-sheet-portrait" aria-hidden="true">{portrait}</span>} onClose={onClose} data-component="RelationSheet">
    <div className="relation-sheet-choices" role="radiogroup" aria-label={t("people.knowTitle", { name })}>
      {CHOICES.map(({ id, icon, label }) => <button key={id} type="button" role="radio" aria-checked={relation === id} onClick={() => { if (relation !== id) onRelation(id); onClose(); }}>
        <Lucide name={icon} size={40} filled={relation === id} /><span>{label()}</span>
      </button>)}
    </div>
    <div className="relation-sheet-actions">
      {actions.map(({ icon, label, onSelect }) => <button key={label} type="button" onClick={() => { onClose(); onSelect(); }}><Lucide name={icon} size={18} />{label}</button>)}
    </div>
  </BottomSheet>;
}
