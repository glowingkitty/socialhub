import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import "./DummyLabel.css";

export default function DummyLabel({ overlay = false }: { overlay?: boolean }) {
  return <span className={overlay ? "dummy-label dummy-label-overlay" : "dummy-label"}>{t("shell.dummy")}</span>;
}

/** The small note where an action on demo filler would be (texts: `FILLER_HINT`, demo-filler.ts). */
export function DummyHint({ children }: { children: ReactNode }) {
  return <p className="dummy-hint" role="note">{children}</p>;
}
