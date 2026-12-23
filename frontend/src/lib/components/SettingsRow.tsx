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
import { useId, type ReactNode } from "react";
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

function Body({ icon, label, detail, tone, detailId }: Common & { detailId?: string }) {
  return <>
    <span className="settings-row-icon" data-tone={tone} aria-hidden="true">{icon}</span>
    <span className="settings-row-text">
      <span className="settings-row-label">{label}</span>
      {detail ? <span className="settings-row-detail" id={detailId}>{detail}</span> : null}
    </span>
  </>;
}

/** A row that opens something (trailing arrow) or does something at once. */
export function SettingsRow({ trailing = "arrow", onClick, disabled, testId, ...body }: Common & { trailing?: "arrow" | "none"; onClick: () => void; disabled?: boolean; testId?: string }) {
  return <button type="button" className="settings-row" onClick={onClick} disabled={disabled} data-testid={testId} data-component="SettingsRow">
    <Body {...body} />
    {trailing === "arrow" ? <span className="settings-row-trailing settings-row-arrow">{arrow}</span> : null}
  </button>;
}

/** A row with an on/off switch. The whole row toggles it. */
export function SettingsSwitchRow({ checked, onChange, disabled, testId, ...body }: Common & { checked: boolean; onChange: (checked: boolean) => void; disabled?: boolean; testId?: string }) {
  const detailId = useId();
  return <label className="settings-row" data-disabled={disabled || undefined} data-component="SettingsRow">
    <Body {...body} detailId={body.detail ? detailId : undefined} />
    <span className="settings-row-trailing">
      <input type="checkbox" role="switch" className="settings-row-input" checked={checked} disabled={disabled}
        aria-describedby={body.detail ? detailId : undefined} data-testid={testId}
        onChange={(event) => onChange(event.currentTarget.checked)} />
      <span className="settings-row-switch" aria-hidden="true" />
    </span>
  </label>;
}

export interface ChoiceOption<T extends string> extends Common { value: T }

/** One choice out of several: real radios, drawn as rows with a check mark. */
export function SettingsChoiceRows<T extends string>({ label, value, options, onChange, disabled }: { label: string; value: T; options: ChoiceOption<T>[]; onChange: (value: T) => void; disabled?: boolean }) {
  const name = useId();
  return <div className="settings-rows" role="radiogroup" aria-label={label} data-component="SettingsRow">
    {options.map((option) => {
      const detailId = `${name}-${option.value}`;
      const selected = option.value === value;
      return <label key={option.value} className="settings-row" data-selected={selected || undefined} data-disabled={disabled || undefined}>
        <Body {...option} detailId={option.detail ? detailId : undefined} />
        <span className="settings-row-trailing settings-row-check">
          <input type="radio" className="settings-row-input" name={name} value={option.value} checked={selected} disabled={disabled}
            aria-describedby={option.detail ? detailId : undefined} onChange={() => onChange(option.value)} />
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
