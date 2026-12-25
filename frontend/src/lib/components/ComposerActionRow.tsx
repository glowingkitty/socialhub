import { useId, useLayoutEffect, useRef, type ReactNode } from "react";
import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import Icon from "./Icon";
import Lucide, { type LucideName } from "./Lucide";
import MentionIcon from "./MentionIcon";
import { EditorIconSvg } from "./PhotoEditorIcons";
import "./ComposerActionRow.css";

type ActionIcon = "photos" | "file" | "location" | "poll" | "sketch" | "project" | "schedule" | "camera" | "microphone" | "drafts";

export interface ComposerAction {
  icon: ActionIcon;
  label: string;
  disabled?: boolean;
  unavailable?: boolean;
  run: () => void;
}

const REFINED_ICONS: Partial<Record<ActionIcon, LucideName>> = { photos: "image", file: "file-text", location: "map-pin", poll: "chart-column", sketch: "pencil", project: "folder-kanban", schedule: "clock", camera: "camera", microphone: "mic" };

export function ComposerActionIcon({ icon }: { icon: ActionIcon }) {
  if (REFINED && REFINED_ICONS[icon]) return <Lucide name={REFINED_ICONS[icon]} size={22} />;
  if (icon === "sketch") return <EditorIconSvg name="draw" size={20} />;
  if (icon === "project") return <MentionIcon kind="project" />;
  if (icon === "location") return <Icon name="spaces" width={18} height={20} />;
  if (icon === "camera") return <Icon name="camera" width={22} height={18} />;
  if (icon === "file") return <Icon name="attachment" width={22} height={22} />;
  if (icon === "microphone") return <Icon name="microphone" width={14} height={20} />;
  return <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor"
    strokeWidth="2" strokeLinecap="round" aria-hidden="true">
    {icon === "poll" ? <path d="M5 19v-5m7 5V5m7 14v-9" />
      : icon === "photos" ? <><rect x="3" y="4" width="18" height="16" rx="3" /><circle cx="9" cy="9" r="1" /><path d="m4 17 4-4 3 3 5-6 4 5" /></>
      : icon === "drafts" ? <><path d="M7 3h7l4 4v14H7z" /><path d="M14 3v4h4M10 12h5m-5 4h5" /></>
      : <><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3 2" /></>}
  </svg>;
}

export default function ComposerActionRow({ open, onOpen, actions, children, disabled }: {
  open: boolean;
  onOpen: (open: boolean) => void;
  actions: ComposerAction[];
  children: ReactNode;
  disabled?: boolean;
}) {
  const id = useId();
  const toggle = useRef<HTMLButtonElement>(null);
  const strip = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    if (open && strip.current) strip.current.scrollLeft = 0;
  }, [open]);

  function close() {
    toggle.current?.focus();
    onOpen(false);
  }

  return <div className="composer-action-row" data-actions-open={open || undefined} onKeyDown={(event) => {
    if (open && event.key === "Escape") {
      event.stopPropagation();
      close();
    }
  }}>
    <button ref={toggle} type="button" className="composer-circle composer-action-toggle" aria-expanded={open} aria-controls={id}
      aria-label={t(open ? "common.close" : "common.add")} disabled={disabled && !open}
      onClick={open ? close : () => onOpen(true)}>
      <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2"
        strokeLinecap="round" aria-hidden="true"><path d="M12 5v14M5 12h14" /></svg>
    </button>
    <div className="composer-action-stage">
      <div className="composer-action-normal" inert={open} aria-hidden={open || undefined}>{children}</div>
      <div className="composer-action-strip" ref={strip} id={id} inert={!open} aria-hidden={!open || undefined}>
        <div className="composer-action-options">
          {actions.map(({ icon, label, disabled, unavailable, run }) => <button key={icon} type="button" className="composer-circle"
            aria-label={label} title={label} aria-disabled={unavailable || undefined} disabled={disabled} onClick={() => { close(); run(); }}>
            <ComposerActionIcon icon={icon} />
          </button>)}
        </div>
      </div>
    </div>
  </div>;
}
