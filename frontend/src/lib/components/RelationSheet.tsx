import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import { usePictureTint } from "#lib/picture-tint";
import BottomSheet from "./BottomSheet";
import ReachIcon from "./ReachIcon";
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
const CHOICES: { id: Relation; reach: "close" | "met"; label: () => string }[] = [
  { id: "close-friend", reach: "close", label: () => t("profile.relationClose") },
  { id: "met", reach: "met", label: () => t("profile.relationMet") },
];

/** "How do you know Lena?" (docs/ui/refined, `PopPhRel4`): one tap chooses and closes. */
export default function RelationSheet({ name, photo, portrait, relation, onRelation, actions, onClose }: Props) {
  const tint = usePictureTint(photo);
  return <BottomSheet className="relation-sheet" heading={t("people.knowTitle", { name })} tint={tint} picture={<span className="relation-sheet-portrait" aria-hidden="true">{portrait}</span>} onClose={onClose} data-component="RelationSheet">
    <div className="relation-sheet-choices" role="radiogroup" aria-label={t("people.knowTitle", { name })}>
      {CHOICES.map(({ id, reach, label }) => <button key={id} type="button" role="radio" aria-checked={relation === id} onClick={() => { if (relation !== id) onRelation(id); onClose(); }}>
        <ReachIcon value={reach} size={40} /><span>{label()}</span>
      </button>)}
    </div>
    <div className="relation-sheet-actions">
      {actions.map(({ icon, label, onSelect }) => <button key={label} type="button" onClick={() => { onClose(); onSelect(); }}><Lucide name={icon} size={18} />{label}</button>)}
    </div>
  </BottomSheet>;
}
