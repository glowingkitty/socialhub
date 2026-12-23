/**
 * The settings menu behind ••• (top left): a short list of groups with icons, each opening its
 * own page with one back button ("‹ Settings"). Every former menu item lives in one of the
 * groups; the menu scrolls, so nothing falls off small screens. "Delete account" is the last row
 * and opens its confirmation directly. The Apple app mirrors this in `SettingsMenu.swift`.
 */
import { useEffect, useRef, useState, type ReactNode } from "react";
import { SettingsRow } from "./SettingsRow";
import "./SettingsMenu.css";
import { t } from "#lib/i18n";

export type SettingsIconName = "account" | "plan" | "privacy" | "security" | "notifications" | "connected" | "appearance" | "ai" | "storage" | "backups" | "data" | "legal" | "removal" | "problem" | "about" | "delete";

export interface SettingsGroup {
  id: string;
  label: string;
  icon: SettingsIconName;
  /** The group's page. */
  content?: ReactNode;
  /** A row that acts at once instead of opening a page (Delete account). */
  onSelect?: () => void;
  danger?: boolean;
  /** The card it sits in on the menu (owner, 23 Dec 2026: grouped by what people look for). */
  section?: SettingsMenuSection;
  /** A short current value shown before the arrow ("Light", "@ada"). */
  value?: string;
}

/** Menu cards, in order; a group not in MENU_LAYOUT goes at the end of the first card. */
export type SettingsMenuSection = "you" | "privacy" | "app" | "data" | "help" | "danger";
const SECTION_TITLES: Partial<Record<SettingsMenuSection, () => string>> = {
  privacy: () => t("settings.sectionPrivacy"),
  app: () => t("settings.sectionApp"),
  data: () => t("settings.sectionData"),
  help: () => t("settings.sectionHelp"),
};
const SECTION_ORDER: SettingsMenuSection[] = ["you", "privacy", "app", "data", "help", "danger"];
/**
 * Where each group sits, most used first within its card. Apple: SettingsGroup.menuSection and
 * SettingsGroup.allCases order (SettingsGroups.swift) — keep the two in step.
 */
export const MENU_LAYOUT: [string, SettingsMenuSection][] = [
  ["account", "you"], ["plan", "you"],
  ["privacy", "privacy"], ["security", "privacy"],
  ["notifications", "app"], ["appearance", "app"], ["ai", "app"], ["connected", "app"],
  ["storage", "data"], ["backups", "data"], ["data", "data"],
  ["report-problem", "help"], ["removal", "help"], ["legal", "help"], ["about", "help"],
  ["delete", "danger"],
];
const layoutIndex = (id: string) => { const index = MENU_LAYOUT.findIndex(([group]) => group === id); return index < 0 ? MENU_LAYOUT.length : index; };
const sectionOf = (group: SettingsGroup): SettingsMenuSection => group.section ?? MENU_LAYOUT.find(([id]) => id === group.id)?.[1] ?? "you";

/** Original line icons (24×24, currentColor). */
const ICON_PATHS: Record<SettingsIconName, string> = {
  // A clock with an arrow running back round it: history you can bring back.
  backups: "M4 12a8 8 0 1 0 2.4-5.7M4 4.5v3.8h3.8M12 8v4.5l3 2",
  // A star: the plan and its limits.
  plan: "M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8-4.3-4.1 5.9-.9z",
  account: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm-7 8c.8-3.4 3.6-5.5 7-5.5s6.2 2.1 7 5.5",
  privacy: "M7 10V7.5a5 5 0 0 1 10 0V10M6 10h12v10H6zM12 14v2.5",
  security: "M12 3.5 5 6.5v5c0 4.3 2.9 7.9 7 9 4.1-1.1 7-4.7 7-9v-5zM9 12l2 2 4-4",
  notifications: "M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 1.5h-15zM10 20.5a2.2 2.2 0 0 0 4 0",
  connected: "M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1.2 1.2M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1.2-1.2",
  appearance: "M12 3.5a8.5 8.5 0 1 0 0 17c1.2 0 1.8-.8 1.8-1.7 0-1.3-1-1.6-1-2.6 0-.9.7-1.5 1.7-1.5H17a3.5 3.5 0 0 0 3.5-3.5c0-4.3-3.8-7.7-8.5-7.7ZM8 11h.01M11 7.5h.01M15.5 8.5h.01",
  ai: "M12 2l2.4 7.6L22 12l-7.6 2.4L12 22l-2.4-7.6L2 12l7.6-2.4L12 2Z",
  storage: "M4.5 7.5c0-1.9 3.4-3.5 7.5-3.5s7.5 1.6 7.5 3.5-3.4 3.5-7.5 3.5-7.5-1.6-7.5-3.5Zm0 0v9c0 1.9 3.4 3.5 7.5 3.5s7.5-1.6 7.5-3.5v-9M4.5 12c0 1.9 3.4 3.5 7.5 3.5s7.5-1.6 7.5-3.5",
  data: "M8 4v13M8 4 4.5 7.5M8 4l3.5 3.5M16 20V7M16 20l-3.5-3.5M16 20l3.5-3.5",
  legal: "M7 3.5h7l4 4V20.5H7zM14 3.5v4h4M9.5 12h6M9.5 15.5h6",
  removal: "M6 20.5V4M6 4.5h11.5l-2.5 4 2.5 4H6",
  // A speech bubble with "!": something isn't working (Report a problem).
  problem: "M20 17H9l-5 3V5h16zM12 8.5V12M12 14.5h.01",
  about: "M12 20.5a8.5 8.5 0 1 0 0-17 8.5 8.5 0 0 0 0 17ZM12 11v5.5M12 7.8h.01",
  delete: "M5 7h14M10 7V4.5h4V7M7 7l1 13h8l1-13M10.5 10.5v6M13.5 10.5v6",
};

export function SettingsIcon({ name }: { name: SettingsIconName }) {
  return (
    <svg className="settings-icon" viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" focusable="false">
      <path d={ICON_PATHS[name]} fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

export default function SettingsMenu({ groups, onClose, className = "", initialOpen = null }: { groups: SettingsGroup[]; onClose: () => void; className?: string; /** A group page to open at once (a deep link). */ initialOpen?: string | null }) {
  const [open, setOpen] = useState<string | null>(initialOpen);
  const current = groups.find((group) => group.id === open && group.content);
  const back = useRef<HTMLButtonElement>(null);
  const lastRow = useRef<string | null>(null);
  const root = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (current) back.current?.focus();
    else if (lastRow.current) root.current?.querySelector<HTMLElement>(`[data-settings-group="${lastRow.current}"] button`)?.focus();
    root.current?.scrollTo?.({ top: 0 });
  }, [current?.id]);

  return (
    <div ref={root} className={`settings-menu ${className}`} role="dialog" aria-label={t("settings.title")} data-component="SettingsMenu"
      onKeyDown={(event) => {
        if (event.key !== "Escape") return;
        // A sheet opened from a settings page closes itself; the page stays.
        if ((event.target as HTMLElement).closest?.("dialog")) return;
        event.stopPropagation();
        if (current) setOpen(null);
        else onClose();
      }}>
      {current ? (
        <>
          <div className="settings-head" data-component="SettingsMenu">
            <button ref={back} type="button" className="settings-back" onClick={() => setOpen(null)} aria-label={t("settings.backToSettings")} data-component="SettingsMenu">
              <span aria-hidden="true">‹</span> {t("settings.title")}
            </button>
            <button type="button" className="settings-close" aria-label={t("settings.closeSettings")} onClick={onClose} data-component="SettingsMenu">×</button>
          </div>
          <h2 className="settings-title" data-component="SettingsMenu"><SettingsIcon name={current.icon} />{current.label}</h2>
          <div className="settings-page" role="group" aria-label={current.label} data-settings-page={current.id} data-component="SettingsMenu">
            {current.content}
          </div>
        </>
      ) : (
        <>
          <div className="settings-head" data-component="SettingsMenu">
            <h2 data-component="SettingsMenu">{t("settings.title")}</h2>
            <button type="button" className="settings-close" aria-label={t("settings.closeSettings")} onClick={onClose} data-component="SettingsMenu">×</button>
          </div>
          {SECTION_ORDER.map((section) => {
            const rows = groups.filter((group) => sectionOf(group) === section).sort((a, b) => layoutIndex(a.id) - layoutIndex(b.id));
            if (!rows.length) return null;
            const title = SECTION_TITLES[section]?.();
            return <div key={section} className="settings-menu-section" data-settings-section={section} data-component="SettingsMenu">
              {title ? <h3 className="settings-menu-caption" data-component="SettingsMenu">{title}</h3> : null}
              <ul className="settings-rows settings-groups" data-grouped="" aria-label={title} data-component="SettingsMenu">
                {rows.map((group) => (
                  <li key={group.id} data-settings-group={group.id} data-danger={group.danger || undefined} data-component="SettingsMenu">
                    <SettingsRow icon={<SettingsIcon name={group.icon} />} label={group.label} value={group.value}
                      tone={group.danger ? "danger" : undefined} trailing={group.onSelect ? "none" : "arrow"}
                      onClick={() => {
                        lastRow.current = group.id;
                        if (group.onSelect) group.onSelect();
                        else setOpen(group.id);
                      }} />
                  </li>
                ))}
              </ul>
            </div>;
          })}
        </>
      )}
    </div>
  );
}

/**
 * A page inside a group page (Account and profile → Moderation status): its own open state, so
 * leaving the group and coming back starts at the group page. `initial` opens it at once (a deep
 * link); `onShown` lets the caller forget that request.
 */
export function SettingsSubpage({ initial = false, onShown, children }: {
  initial?: boolean;
  onShown?: () => void;
  children: (open: boolean, setOpen: (open: boolean) => void) => ReactNode;
}) {
  const [open, setOpen] = useState(initial);
  useEffect(() => { if (initial) onShown?.(); }, []);
  return <>{children(open, setOpen)}</>;
}
