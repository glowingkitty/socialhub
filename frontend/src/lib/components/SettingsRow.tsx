/**
 * The shared settings row (owner, 23 Dec 2026): icon on the left, a short label, at most one
 * short line below, and a trailing control (switch, check mark or arrow). Every settings screen
 * and option list uses it, so labels always share one left edge and the control sits inside the
 * row. Native: SettingsRow.swift (SocialHubKit design).
 *
 * - `SettingsRow` with `trailing="arrow"` or nothing: a button that opens something.
 * - `SettingsSwitchRow`: a real checkbox with `role="switch"`, drawn in the app's colours.
 * - `SettingsChoiceRows`: real radio buttons (keyboard and screen reader semantics), drawn as
 *   full-width rows with a check mark on the selected one. No browser radio is ever visible.
 */
import { useId, useState, type MouseEvent as ReactMouseEvent, type ReactNode } from "react";
import BottomSheet from "./BottomSheet";
import SettingsGlyph, { type SettingsGlyphName } from "./SettingsGlyph";
import { t } from "#lib/i18n";
import "./SettingsRow.css";

interface Common {
  icon: ReactNode;
  label: string;
  /** At most one short line. */
  detail?: string;
  /** Destructive choices (e.g. delete) use the danger colour for the icon. */
  tone?: "danger";
}

const check = <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="m5 12.5 4.5 4.5L19 7.5" /></svg>;
const arrow = <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="m9 5 7 7-7 7" /></svg>;

function Body({ icon, label, detail, tone, detailId, labelId }: Common & { detailId?: string; labelId?: string }) {
  return <>
    <span className="settings-row-icon" data-tone={tone} aria-hidden="true">{icon}</span>
    <span className="settings-row-text">
      <span className="settings-row-label" id={labelId}>{label}</span>
      {detail ? <span className="settings-row-detail" id={detailId}>{detail}</span> : null}
    </span>
  </>;
}

/** A row that only shows something (your username), with no action. */
export function SettingsInfoRow({ testId, ...body }: Common & { testId?: string }) {
  return <div className="settings-row" data-info data-testid={testId} data-component="SettingsRow">
    <Body {...body} />
  </div>;
}

/** A row that is a link (a page in the app, a legal document, a tool that opens in a new page). */
export function SettingsLinkRow({ href, onClick, external, testId, ...body }: Common & { href: string; onClick?: (event: ReactMouseEvent<HTMLAnchorElement>) => void; /** Opens outside the app: a box-arrow instead of the arrow. */ external?: boolean; testId?: string }) {
  const labelId = useId(), detailId = useId();
  return <a className="settings-row" href={href} onClick={onClick} data-testid={testId} data-component="SettingsRow"
    aria-labelledby={labelId} aria-describedby={body.detail ? detailId : undefined}>
    <Body {...body} labelId={labelId} detailId={body.detail ? detailId : undefined} />
    <span className="settings-row-trailing settings-row-arrow">{external ? <SettingsGlyph name="external" size={18} /> : arrow}</span>
  </a>;
}

/** A row that opens something (trailing arrow) or does something at once. */
export function SettingsRow({ trailing = "arrow", onClick, disabled, testId, expanded, value, adornment, ...body }: Common & { trailing?: "arrow" | "none"; onClick: () => void; disabled?: boolean; testId?: string; /** A row that shows its detail on tap. */ expanded?: boolean; /** The current value, short ("Dark", "2 days", "3"), shown before the arrow. */ value?: string; /** Small icons before the arrow; they carry their own spoken name. */ adornment?: ReactNode }) {
  // The name is the label; the line under it and the current value are its description.
  const labelId = useId(), detailId = useId(), valueId = useId();
  const described = [body.detail ? detailId : "", value ? valueId : ""].filter(Boolean).join(" ") || undefined;
  return <button type="button" className="settings-row" onClick={onClick} disabled={disabled} aria-expanded={expanded} data-testid={testId} data-component="SettingsRow"
    aria-labelledby={labelId} aria-describedby={described}>
    <Body {...body} labelId={labelId} detailId={body.detail ? detailId : undefined} />
    {value !== undefined || adornment || trailing === "arrow" ? <span className="settings-row-trailing settings-row-arrow">
      {adornment}
      {value !== undefined ? <span className="settings-row-value" id={valueId}>{value}</span> : null}
      {trailing === "arrow" ? arrow : null}
    </span> : null}
  </button>;
}

/** A row with an on/off switch. The whole row toggles it. */
export function SettingsSwitchRow({ checked, onChange, disabled, testId, name, ...body }: Common & { checked: boolean; onChange: (checked: boolean) => void; disabled?: boolean; testId?: string;
  /** A full spoken name when the label alone is short ("Videos on mobile data" for "Mobile data"). */
  name?: string }) {
  const detailId = useId(), labelId = useId();
  return <label className="settings-row" data-disabled={disabled || undefined} data-component="SettingsRow">
    <Body {...body} labelId={labelId} detailId={body.detail ? detailId : undefined} />
    <span className="settings-row-trailing">
      <input type="checkbox" role="switch" className="settings-row-input" checked={checked} disabled={disabled}
        aria-labelledby={name ? undefined : labelId} aria-label={name} aria-describedby={body.detail ? detailId : undefined} data-testid={testId}
        onChange={(event) => onChange(event.currentTarget.checked)} />
      <span className="settings-row-switch" aria-hidden="true" />
    </span>
  </label>;
}

export interface ChoiceOption<T extends string> extends Common { value: T; /** A full spoken name when the label is a short form. */ name?: string }

/** One choice out of several: real radios, drawn as rows with a check mark. */
export function SettingsChoiceRows<T extends string>({ label, value, options, onChange, disabled, onPick }: { label: string; value: T; options: ChoiceOption<T>[]; onChange: (value: T) => void; disabled?: boolean; /** Any choice made, also the current one (a choices sheet closes). */ onPick?: (value: T) => void }) {
  const name = useId();
  return <div className="settings-rows" role="radiogroup" aria-label={label} data-component="SettingsRow">
    {options.map((option) => {
      const detailId = `${name}-${option.value}`;
      const selected = option.value === value;
      return <label key={option.value} className="settings-row" data-selected={selected || undefined} data-disabled={disabled || undefined}>
        <Body {...option} labelId={`${detailId}-label`} detailId={option.detail ? detailId : undefined} />
        <span className="settings-row-trailing settings-row-check">
          <input type="radio" className="settings-row-input" name={name} value={option.value} checked={selected} disabled={disabled}
            aria-labelledby={option.name ? undefined : `${detailId}-label`} aria-label={option.name} aria-describedby={option.detail ? detailId : undefined} onChange={() => onChange(option.value)}
            onClick={() => onPick?.(option.value)}
            onKeyUp={(event) => {
              if (event.key !== "Enter") return;
              if (!selected) onChange(option.value);
              onPick?.(option.value);
            }} />
          {selected ? check : null}
        </span>
      </label>;
    })}
  </div>;
}

type AnyRowProps =
  | ({ kind: "choice" } & Parameters<typeof SettingsChoiceRows<string>>[0])
  | ({ kind: "switch" } & Parameters<typeof SettingsSwitchRow>[0])
  | ({ kind: "arrow" } & Parameters<typeof SettingsRow>[0]);

/** One entry point by kind (component previews and generated settings lists). */
export default function SettingsRowAny(props: AnyRowProps) {
  if (props.kind === "choice") return <SettingsChoiceRows {...props} />;
  if (props.kind === "switch") return <SettingsSwitchRow {...props} />;
  return <SettingsRow {...props} />;
}

/** An explanation behind "More about these settings": the row's label and the full text. */
export interface SettingsMore { label: string; text: ReactNode }

/**
 * A settings section: a large icon heading and its rows in one card. Longer explanations go in
 * `more` and open in a sheet from the last row, so the page itself stays one line per setting.
 * `status` is the section's save/error line (polite live region).
 */
export function SettingsSection({ icon, title, children, more, status, testId }: {
  icon: SettingsGlyphName; title: string; children: ReactNode; more?: SettingsMore[]; status?: string; testId?: string;
}) {
  const id = useId();
  const [open, setOpen] = useState(false);
  return <section className="settings-section" aria-labelledby={id} data-testid={testId} data-component="SettingsSection">
    <h3 className="settings-section-title" id={id}>
      <span className="settings-section-glyph" aria-hidden="true"><SettingsGlyph name={icon} /></span>
      {title}
    </h3>
    <div className="settings-rows" data-grouped="">
      {children}
      {more?.length ? <SettingsRow icon={<SettingsGlyph name="info" />} label={t("settings.moreAbout")} onClick={() => setOpen(true)} testId="settings-more" /> : null}
    </div>
    <p className="settings-status" role="status">{status}</p>
    {open && more ? <BottomSheet heading={title} onClose={() => setOpen(false)} className="settings-more-sheet" data-component="SettingsSection">
      <dl className="settings-more">
        {more.map((item) => <div key={item.label}><dt>{item.label}</dt><dd>{item.text}</dd></div>)}
      </dl>
    </BottomSheet> : null}
  </section>;
}

/**
 * A row that shows the current choice and opens a sheet of choice rows (no browser <select>).
 * The sheet closes on choosing.
 */
export function SettingsValueRow<T extends string>({ icon, label, detail, value, options, onChange, disabled, testId, display }: {
  icon: ReactNode; label: string; detail?: string; value: T; options: ChoiceOption<T>[]; onChange: (value: T) => void; disabled?: boolean; testId?: string;
  /** A short form of the current choice for the row ("Automatic" for "System default (English)"). */
  display?: string;
}) {
  const [open, setOpen] = useState(false);
  const current = options.find((option) => option.value === value);
  return <>
    <SettingsRow icon={icon} label={label} detail={detail} value={display ?? current?.label ?? ""} onClick={() => setOpen(true)} disabled={disabled} testId={testId} expanded={open} />
    {open ? <BottomSheet heading={label} onClose={() => setOpen(false)} className="settings-choice-sheet" data-component="SettingsValueRow">
      <SettingsChoiceRows label={label} value={value} options={options} onChange={onChange} onPick={() => setOpen(false)} />
    </BottomSheet> : null}
  </>;
}

/** A short notice that must stay visible (something blocked, a cost, what others can see). */
export function SettingsNotice({ children, tone }: { children: ReactNode; tone?: "warning" }) {
  return <p className="settings-notice" data-tone={tone} data-component="SettingsNotice">{children}</p>;
}

/** A row that opens a bottom sheet with more (a list, a short form, an explanation). */
export function SettingsSheetRow({ icon, label, detail, value, tone, heading, children, testId, disabled }: {
  icon: ReactNode; label: string; detail?: string; value?: string; tone?: "danger"; heading?: string; children: (close: () => void) => ReactNode; testId?: string; disabled?: boolean;
}) {
  const [open, setOpen] = useState(false);
  return <>
    <SettingsRow icon={icon} label={label} detail={detail} value={value} tone={tone} onClick={() => setOpen(true)} testId={testId} disabled={disabled} expanded={open} />
    {open ? <BottomSheet heading={heading ?? label} onClose={() => setOpen(false)} className="settings-sheet" data-component="SettingsSheetRow">
      <div className="settings-sheet-body">{children(() => setOpen(false))}</div>
    </BottomSheet> : null}
  </>;
}

/** A section's save or error line inside its card (polite live region; takes no room when empty). */
export function SettingsStatus({ children, alert }: { children?: ReactNode; /** A failure the person must notice. */ alert?: boolean }) {
  return <p className="settings-status" role={alert ? "alert" : "status"}>{children}</p>;
}
