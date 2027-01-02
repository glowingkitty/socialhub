/**
 * The settings menu of the refined design (docs/ui/refined, boards `R2Settings`, `PadSettings`,
 * `MacSettings`, `R2Privacy`, `PadPrivacy`): the own profile on top, then You, Your safety, This app
 * and Help, each group with its own icon colour. It fills the screen; on a laptop the list stays on
 * the left and the open page sits in a rounded pane beside it. Settings that have no row on the
 * boards are the last rows of the page they belong to (`INSIDE`), so nothing is lost.
 */
import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";
import type { LucideName } from "#lib/design/generated/lucide";
import { t } from "#lib/i18n";
import { useSettingsValues } from "#lib/settings-values";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import { SettingsRow } from "./SettingsRow";
import "./RefinedSettingsMenu.css";

export interface RefinedSettingsGroup {
  id: string;
  label: string;
  /** The group's page; a function gets `open` for the pages inside it, and `back`. */
  content?: ReactNode | ((go: { open: (page: string) => void; back: () => void }) => ReactNode);
  /** A page opened from this group's own rows; it has no row of its own here. */
  inside?: string;
  /** A row that acts at once instead of opening a page (Learn more, Delete account). */
  onSelect?: () => void;
  danger?: boolean;
  /** A short current value shown before the arrow ("Dark"). */
  value?: string;
}
export interface SettingsMe { name: string; handle: string; avatar?: string; onOpen: () => void }

type Section = "you" | "safety" | "app" | "help";
const SECTIONS: { id: Section; title: () => string; groups: string[] }[] = [
  { id: "you", title: () => t("settings.refinedYou"), groups: ["account", "plan", "connected"] },
  { id: "safety", title: () => t("settings.refinedSafety"), groups: ["privacy", "security", "notifications"] },
  { id: "app", title: () => t("settings.refinedApp"), groups: ["appearance", "ai", "storage", "backups"] },
  { id: "help", title: () => t("settings.refinedHelp"), groups: ["learn-more", "report-problem", "legal"] },
];
/** Not on the boards: a row at the end of this group's page. */
export const INSIDE: Record<string, string> = { data: "storage", removal: "legal", about: "legal" };
const ICONS: Record<string, LucideName> = {
  account: "user-round", plan: "credit-card", connected: "share-2", privacy: "lock", security: "shield-check", notifications: "bell",
  appearance: "palette", ai: "sparkles", storage: "hard-drive", backups: "archive-restore", "report-problem": "life-buoy", legal: "scale", "learn-more": "circle-help",
  delete: "trash-2", data: "contact", removal: "flag", about: "circle-help",
};
const parentOf = (group: RefinedSettingsGroup) => group.inside ?? INSIDE[group.id];
const sectionOf = (id: string): Section => SECTIONS.find(({ groups }) => groups.includes(id))?.id ?? "help";
const hue = (section: Section) => ({ "--settings-hue": `var(--settings-${section})` }) as CSSProperties;

export default function RefinedSettingsMenu({ groups, onClose, className = "", initialOpen = null, me }: {
  groups: RefinedSettingsGroup[]; onClose: () => void; className?: string; initialOpen?: string | null; me?: SettingsMe;
}) {
  const [open, setOpen] = useState<string | null>(initialOpen);
  const values = useSettingsValues();
  const current = groups.find((group) => group.id === open && group.content);
  const parent = current && groups.find((group) => group.id === parentOf(current));
  const root = useRef<HTMLDivElement>(null), page = useRef<HTMLDivElement>(null);
  const lastRow = useRef<string | null>(null);
  const back = () => { lastRow.current = open; setOpen(parent?.id ?? null); };

  useEffect(() => {
    const row = lastRow.current && root.current?.querySelector<HTMLElement>(`[data-settings-group="${lastRow.current}"] button`);
    if (row) row.focus();
    else if (current) page.current?.querySelector<HTMLElement>(".settings-back")?.focus();
    else root.current?.querySelector<HTMLElement>(".settings-close")?.focus({ preventScroll: true });
    lastRow.current = null;
    page.current?.scrollTo?.({ top: 0 });
  }, [current?.id]);

  const rows = (list: RefinedSettingsGroup[]) => <ul className="settings-rows settings-groups" data-grouped="">
    {list.map((group) => <li key={group.id} data-settings-group={group.id} data-current={current && (parent ?? current).id === group.id ? "" : undefined}>
      <SettingsRow icon={<Lucide name={ICONS[group.id] ?? "circle-help"} size={21} />} label={group.label}
        value={values[group.id]?.value ?? (group.id === "account" ? undefined : group.value)} adornment={values[group.id]?.adornment}
        tone={group.danger ? "danger" : undefined} trailing={group.danger ? "none" : "arrow"}
        onClick={() => { if (group.onSelect) group.onSelect(); else setOpen(group.id); }} />
    </li>)}
  </ul>;
  const nested = current ? groups.filter((group) => !group.inside && parentOf(group) === current.id) : [];

  return (
    <div ref={root} className={`settings-menu refined-settings ${className}`} role="dialog" aria-label={t("settings.title")}
      data-page={current ? "" : undefined} data-component="SettingsMenu"
      onKeyDown={(event) => {
        // A sheet opened from a settings page closes itself; the page stays.
        if (event.key !== "Escape" || (event.target as HTMLElement).closest?.("dialog")) return;
        event.stopPropagation();
        if (current) back();
        else onClose();
      }}>
      <div className="refined-settings-list">
        <div className="refined-settings-column">
          <div className="refined-settings-head">
            <h2>{t("settings.title")}</h2>
            <RoundButton icon="x" size={48} label={t("settings.closeSettings")} className="settings-close" onClick={onClose} />
          </div>
          {me ? <button type="button" className="settings-me" onClick={me.onOpen} aria-label={[t("settings.refinedOpenProfile"), me.name].join(", ")}>
            <span className="settings-me-picture" aria-hidden="true">{me.avatar ? <img src={me.avatar} alt="" /> : me.name.trim().slice(0, 1)}</span>
            <span className="settings-me-text">
              <strong>{me.name}</strong>
              {me.handle ? <span>{me.handle}</span> : null}
              {values.plan?.value ? <span className="settings-me-plan"><Lucide name="credit-card" size={15} />{t("settings.refinedPlanLine", { plan: values.plan.value })}</span> : null}
            </span>
            <Lucide name="chevron-right" size={22} />
          </button> : null}
          {SECTIONS.map(({ id, title, groups: ids }) => {
            const list = ids.flatMap((group) => groups.find((one) => one.id === group) ?? []);
            return list.length ? <section key={id} className="settings-menu-section" data-settings-section={id} style={hue(id)} aria-labelledby={`settings-${id}`}>
              <h3 className="settings-menu-caption" id={`settings-${id}`}>{title()}</h3>
              {rows(list)}
            </section> : null;
          })}
        </div>
      </div>
      {current ? <div ref={page} className="refined-settings-pane" style={hue(sectionOf((parent ?? current).id))}>
        <div className="refined-settings-column">
          <div className="refined-settings-head">
            <RoundButton icon="chevron-left" size={48} iconSize={24} className="settings-back" onClick={back}
              label={parent ? t("a11y.backTo", { label: parent.label }) : t("settings.backToSettings")} />
            <h2>{current.label}</h2>
          </div>
          <div className="settings-page" role="group" aria-label={current.label} data-settings-page={current.id} data-component="SettingsMenu">
            {typeof current.content === "function" ? current.content({ open: setOpen, back }) : current.content}
            {nested.length ? rows(nested) : null}
          </div>
        </div>
      </div> : null}
    </div>
  );
}
