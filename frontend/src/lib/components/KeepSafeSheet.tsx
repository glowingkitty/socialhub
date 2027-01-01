/**
 * "Keep Lena, Ravi and Elif safe": the sheet a guest sees after the third person they met. Behind
 * `GUEST_PLUS`. Native: KeepSafeSheet.swift.
 */
import { useEffect, useState } from "react";
import { t, useLanguage } from "#lib/i18n";
import { formatList } from "#lib/i18n/format";
import { money } from "#lib/billing";
import { GUEST_PLUS } from "#lib/guest-plus";
import { KEEP_SAFE_FROM, keepSafeAsked, keepSafeAskedAt, keepSafeDue, metPeople } from "#lib/keep-safe";
import type { Person } from "#lib/types";
import { useAvatarSrc } from "#lib/use-avatar-src";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import Lucide from "./Lucide";
import "./KeepSafeSheet.css";

type Met = Pick<Person, "id" | "name" | "avatar">;
export interface KeepSafeSheetProps {
  /** The latest three people met. */
  people: Met[];
  /** Plus by the month, in cents. */
  price: number;
  currency: string;
  onPlus: () => void;
  /** Saving a copy oneself; the row is missing until guests can really do it. */
  onCopy?: () => void;
  onClose: () => void;
}

function Face({ person }: { person: Met }) {
  return <img src={useAvatarSrc(person as Person, "medium")} alt="" width={76} height={76} />;
}

export default function KeepSafeSheet({ people, price, currency, onPlus, onCopy, onClose }: KeepSafeSheetProps) {
  useLanguage();
  const names = formatList(people.map(({ name }) => name.trim().split(/\s+/)[0]));
  return <BottomSheet className="keep-safe" heading={t("billing.keepSafeTitle", { names })} note={t("billing.keepSafeBody")} tint="#6b3a28"
    picture={<div className="keep-safe-faces" aria-hidden="true">{people.map((person) => <Face key={person.id} person={person} />)}</div>}
    onClose={onClose} data-component="KeepSafeSheet"
    footer={<div className="keep-safe-actions">
      <MainButton icon="sparkles" label={t("billing.plusSignUp")} onClick={onPlus} />
      <p>{t("billing.keepSafePrice", { price: money(price, currency) })}</p>
      {onCopy ? <button type="button" className="keep-safe-copy" onClick={onCopy}><Lucide name="hard-drive" size={20} />{t("billing.keepSafeCopy")}</button> : null}
      <button type="button" className="keep-safe-later" onClick={onClose}>{t("onboarding.notNow")}</button>
    </div>} />;
}

/** Shows the sheet to a guest when it is due and nothing else is open. Plus's price stands until the plans load. */
export function KeepSafeHost({ people, onSignUp }: { people: Person[]; onSignUp: () => void }) {
  const [shown, setShown] = useState<Person[] | null>(null);
  const met = metPeople(people);
  useEffect(() => {
    if (!GUEST_PLUS || shown || !keepSafeDue(met.length, keepSafeAskedAt())) return;
    const timer = setInterval(() => {
      if (document.querySelector("dialog[open]") || document.visibilityState !== "visible") return;
      clearInterval(timer);
      keepSafeAsked();
      setShown(met.slice(0, KEEP_SAFE_FROM));
    }, 1500);
    return () => clearInterval(timer);
  }, [met.length, shown]);
  return shown ? <KeepSafeSheet people={shown} price={300} currency="eur" onClose={() => setShown(null)} onPlus={() => { setShown(null); onSignUp(); }} /> : null;
}
