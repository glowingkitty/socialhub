import { useId } from "react";
import { t, useLanguage } from "#lib/i18n";
import "./PrivateNameField.css";

/** The longest private name the field accepts (the core allows 200; names are short). */
export const PRIVATE_NAME_MAX = 80;

/** Empty when the private name can be saved, else why not. */
export function privateNameProblem(value: string, required: boolean): string {
  const name = value.trim();
  if (!name) return required ? t("profile.privateNameMissing") || "profile.privateNameMissing" : ""; // never "" (valid) while loading
  if (name.length > PRIVATE_NAME_MAX) return t("profile.privateNameTooLong", { max: PRIVATE_NAME_MAX }) || "profile.privateNameTooLong";
  return "";
}

interface Props {
  value: string;
  onChange: (value: string) => void;
  /** Shown under the field instead of the help text. */
  error?: string;
  disabled?: boolean;
  autoFocus?: boolean;
}

/**
 * The private name: how you introduce yourself (e.g. Christopher), separate from the public
 * username. It is part of the end-to-end encrypted private profile: people who scan your QR
 * code get it as the new contact's name, and connections see it instead of your username.
 */
export default function PrivateNameField({ value, onChange, error = "", disabled = false, autoFocus = false }: Props) {
  useLanguage();
  const id = useId();
  return (
    <div className="private-name-field" data-component="PrivateNameField">
      <label className="pnf-label" htmlFor={`${id}-input`} data-component="PrivateNameField">{t("profile.privateNameLabel")}</label>
      <input id={`${id}-input`} className="pnf-input" name="private-name" autoComplete="given-name" autoCapitalize="words"
        maxLength={PRIVATE_NAME_MAX} placeholder={t("profile.privateNamePlaceholder")} value={value} disabled={disabled} autoFocus={autoFocus}
        aria-invalid={!!error || undefined} aria-describedby={`${id}-help`}
        onChange={(event) => onChange(event.currentTarget.value)} data-component="PrivateNameField" />
      <p id={`${id}-help`} className={error ? "pnf-error" : "pnf-help"} role={error ? "alert" : undefined} data-component="PrivateNameField">
        {error || t("profile.privateNameHelp")}
      </p>
    </div>
  );
}
