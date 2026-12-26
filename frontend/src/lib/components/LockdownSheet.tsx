/**
 * The lockdown sheets (docs/specs/lockdown.md, screens approved by Marco on 25 Dec 2026), shared by
 * the face photo step ("I'd rather not") and Settings > Privacy. On: six tiles → (with saved
 * meeting places) Keep / City only / Delete → its own confirmation for Delete. Once it is on, the
 * same tiles with "Turn off", which says in one line what changes and asks again. "What it can't
 * do" sits behind the info button. Native: LockdownSheet.swift.
 */
import { useRef, useState, type ReactNode } from "react";
import { t, useLanguage } from "#lib/i18n";
import type { PlaceChoice } from "#lib/lockdown";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import Lucide, { type LucideName } from "./Lucide";
import RoundButton from "./RoundButton";
import { IconArt, LOCKDOWN_TINT, ShieldArt } from "./SheetArt";
import "./LockdownSheet.css";

export type LockdownSheetMode = "on" | "off";

export interface LockdownSheetProps {
  /** "on": offer to turn it on. "off": it is on; offer to turn it off. */
  mode: LockdownSheetMode;
  /** Ask about saved meeting places and dates (none during signup). */
  askPlaces?: boolean;
  busy?: boolean;
  onConfirm: (places: PlaceChoice) => void;
  onClose: () => void;
}

const TILES: [LucideName, () => string][] = [
  ["search-x", () => t("privacy.lockdownTileSearch")],
  ["heart", () => t("privacy.lockdownTileLikes")],
  ["map-pin-off", () => t("privacy.lockdownTilePlaces")],
  ["calendar-x", () => t("privacy.lockdownTileEvents")],
  ["folder-x", () => t("privacy.lockdownTileProjects")],
  ["lock-keyhole", () => t("privacy.lockdownTileCode")],
];
const LIMITS: [LucideName, () => string][] = [
  ["image-off", () => t("privacy.lockdownLimitSaved")],
  ["smartphone", () => t("privacy.lockdownLimitPhone")],
  ["server", () => t("privacy.lockdownLimitIp")],
];
const PLACES: [PlaceChoice, LucideName, () => string][] = [
  ["keep", "check", () => t("privacy.lockdownPlacesKeep")],
  ["blur", "building-2", () => t("privacy.lockdownPlacesBlur")],
  ["delete", "trash-2", () => t("privacy.lockdownPlacesDelete")],
];

/** The main button in the middle, with a round one on its left. */
function Bar({ side, children }: { side: ReactNode; children: ReactNode }) {
  return <div className="lockdown-bar">{side}{children}<span aria-hidden="true" /></div>;
}

export default function LockdownSheet({ mode, askPlaces, busy, onConfirm, onClose }: LockdownSheetProps) {
  useLanguage();
  const [step, setStep] = useState<"intro" | "limits" | "places" | "confirmDelete" | "confirmOff">("intro");
  const [places, setPlaces] = useState<PlaceChoice>("keep");
  const choices = useRef<HTMLDivElement>(null);
  const sheet = (heading: string, note: string | undefined, picture: ReactNode, children: ReactNode) =>
    <BottomSheet key={step} className="lockdown-sheet" heading={heading} note={note} picture={picture} tint={LOCKDOWN_TINT} closeDisabled={busy}
      onClose={onClose} data-component="LockdownSheet"><div className="lockdown-body">{children}</div></BottomSheet>;
  const back = (to: typeof step) => <RoundButton icon="chevron-left" size={56} label={t("common.back")} className="lockdown-side" disabled={busy} onClick={() => setStep(to)} />;

  if (step === "limits") return sheet(t("privacy.lockdownLimitsTitle"), undefined, <IconArt name="info" height={130} />, <>
    <ul className="lockdown-limits">{LIMITS.map(([icon, label]) => <li key={icon}><Lucide name={icon} size={23} />{label()}</li>)}</ul>
    <MainButton icon="check" label={t("posts.gotIt")} onClick={() => setStep("intro")} />
  </>);
  if (step === "places") return sheet(t("privacy.lockdownPlacesTitle"), t("privacy.lockdownPlacesNote"), <IconArt name="map" />, <>
    <div ref={choices} className="lockdown-choices" role="radiogroup" aria-label={t("privacy.lockdownPlacesTitle")}
      onKeyDown={(event) => {
        const move = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key];
        if (!move) return;
        event.preventDefault();
        const next = (PLACES.findIndex(([value]) => value === places) + move + PLACES.length) % PLACES.length;
        setPlaces(PLACES[next][0]);
        choices.current?.querySelectorAll<HTMLElement>("button")[next]?.focus();
      }}>
      {PLACES.map(([value, icon, label]) => <button key={value} type="button" role="radio" aria-checked={places === value} tabIndex={places === value ? 0 : -1}
        className="lockdown-tile" disabled={busy} onClick={() => setPlaces(value)}><Lucide name={icon} size={28} />{label()}</button>)}
    </div>
    <MainButton icon="arrow-right" label={t("common.continue")} disabled={busy} data-testid="lockdown-confirm"
      onClick={() => places === "delete" ? setStep("confirmDelete") : onConfirm(places)} />
  </>);
  if (step === "confirmDelete") return sheet(t("privacy.lockdownDeleteTitle"), t("privacy.lockdownDeleteBody"), <IconArt name="trash-2" />,
    <Bar side={back("places")}><MainButton icon="trash-2" label={t("privacy.lockdownDeleteConfirm")} disabled={busy} data-testid="lockdown-delete" onClick={() => onConfirm("delete")} /></Bar>);
  if (step === "confirmOff") return sheet(t("privacy.lockdownOffTitle"), t("privacy.lockdownOffBody"), <ShieldArt />,
    <Bar side={back("intro")}><MainButton icon="shield" label={t("privacy.lockdownTurnOff")} disabled={busy} data-testid="lockdown-confirm" onClick={() => onConfirm("keep")} /></Bar>);

  const on = mode === "on";
  return sheet(on ? t("privacy.lockdownTitle") : t("privacy.lockdownOnTitle"), on ? t("privacy.lockdownLead") : undefined, <ShieldArt />, <>
    <ul className="lockdown-tiles">{TILES.map(([icon, label]) => <li key={icon} className="lockdown-tile"><Lucide name={icon} size={28} />{label()}</li>)}</ul>
    {on ? <p className="lockdown-update">{t("privacy.lockdownUpdateApps")}</p> : null}
    <Bar side={<RoundButton icon="info" size={56} label={t("privacy.lockdownLimitsTitle")} className="lockdown-side" onClick={() => setStep("limits")} data-testid="lockdown-limits" />}>
      {on ? <MainButton icon="shield" label={t("privacy.lockdownTurnOn")} disabled={busy} data-testid="lockdown-turn-on" onClick={() => askPlaces ? setStep("places") : onConfirm("keep")} />
        : <MainButton icon="shield" label={t("privacy.lockdownTurnOff")} disabled={busy} data-testid="lockdown-turn-off" onClick={() => setStep("confirmOff")} />}
    </Bar>
  </>);
}
