import { useLayoutEffect, useRef, type ReactNode } from "react";
import { t } from "#lib/i18n";
import { overflowAccount, type TextOverflow } from "#lib/text-overflow";
import "./OverLimitMark.css";

/**
 * Behind a text field: the same text, with the part a Buffer account would refuse marked
 * (striped background and an underline, not colour alone). The field sits on top with a clear
 * background, so the mark lines up with what is typed. Put it in a `.over-limit-host` wrapper
 * whose field has the class `over-limit-field`.
 */
export function OverLimitBackdrop({ text, overflow }: { text: string; overflow: TextOverflow | null }) {
  if (!overflow) return null;
  return <div className="over-limit-backdrop" aria-hidden="true" data-component="OverLimitMark">
    {text.slice(0, overflow.from)}<mark>{text.slice(overflow.from)}</mark>{"​"}
  </div>;
}

/** "Bluesky (ada.example.org): 88 characters too many", read out by VoiceOver as it changes. */
export function OverLimitNote({ id, overflow }: { id: string; overflow: TextOverflow | null }) {
  return <p id={id} className="over-limit-note" role="status" aria-live="polite" data-component="OverLimitMark">
    {overflow ? t("crosspost.overBy", { account: overflowAccount(overflow.channel), count: overflow.overBy }) : ""}
  </p>;
}

/** A text field with the over-limit mark behind it and the note under it. The mark copies the
 * field's box (padding, border width, type) and follows its scrolling, so it stays under the
 * same characters. */
export default function OverLimitField({ text, overflow, noteId, children }: { text: string; overflow: TextOverflow | null; noteId: string; children: ReactNode }) {
  const host = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const box = host.current;
    const field = box?.querySelector<HTMLElement>(".over-limit-field");
    const mark = box?.querySelector<HTMLElement>(".over-limit-backdrop");
    if (!field || !mark) return;
    const copy = () => {
      const style = getComputedStyle(field);
      for (const key of ["paddingTop", "paddingRight", "paddingBottom", "paddingLeft", "borderTopWidth", "borderRightWidth", "borderBottomWidth", "borderLeftWidth",
        "fontFamily", "fontSize", "fontWeight", "lineHeight", "letterSpacing", "wordSpacing", "textIndent", "boxSizing"] as const) {
        mark.style[key] = style[key];
      }
      mark.style.borderStyle = "solid";
      mark.style.borderColor = "transparent";
      mark.scrollTop = field.scrollTop;
    };
    copy();
    const sync = () => { mark.scrollTop = field.scrollTop; };
    field.addEventListener("scroll", sync);
    const resize = new ResizeObserver(copy);
    resize.observe(field);
    return () => { field.removeEventListener("scroll", sync); resize.disconnect(); };
  }, [overflow, text]);
  return <>
    <div ref={host} className="over-limit-host" data-over={overflow ? "" : undefined}>
      <OverLimitBackdrop text={text} overflow={overflow} />
      {children}
    </div>
    <OverLimitNote id={noteId} overflow={overflow} />
  </>;
}
