import { Suspense, lazy, useEffect, useId, useLayoutEffect, useRef, type ChangeEvent, type KeyboardEvent } from "react";
import { useStore } from "#lib/store";
import { useLocalValue } from "./component-state";
import "./MessageComposer.css";
import Icon from "./Icon";
import { easeInOut, reducedMotion } from "#lib/motion";
import type { MessageSticker } from "#lib/types";

// The emoji/sticker panel loads with its first opening, not with every chat.
const EmojiPanel = lazy(() => import("./EmojiPanel"));

interface Props {
  onSend: (text: string) => void;
  /** Tapping a sticker in the panel sends it as its own message. */
  /** Photos and videos (several at once) or one other file; the draft is the caption. */
  onSendFile?: (text: string, files: File[]) => Promise<void>;
  onSticker?: (sticker: MessageSticker) => void;
  disabled?: boolean;
  /** Files are for accounts only: the attach button stays visible but disabled, with this hint. */
  attachLockedReason?: string;
}

/** Send button entrance: a quick ease-out with a slight spring. */
const SPRING = "cubic-bezier(0.34, 1.4, 0.64, 1)";
const touchFirst = () => typeof window !== "undefined" && window.matchMedia("(pointer: coarse)").matches;

/**
 * Message field with an emoji/sticker panel that takes the keyboard's place, and a Send
 * button that only appears when there is something to send (the field widens otherwise).
 */
export default function MessageComposer(props: Props) {
  useStore();
  const { onSend, onSendFile, onSticker, disabled = false, attachLockedReason } = props;
  const attachHint = useLocalValue(false);
  const draftRef = useLocalValue("");
  const attachmentRef = useLocalValue("");
  const panelRef = useLocalValue(false);
  // Mounted after the first opening, so closing can animate.
  const panelMountedRef = useLocalValue(false);
  const sendingRef = useLocalValue(false);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const inputRef = useRef<HTMLTextAreaElement>(null);
  const sendRef = useRef<HTMLButtonElement>(null);
  const caret = useRef<number | null>(null);
  const panelId = useId();
  const hasContent = !!draftRef.current.trim() || !!attachmentRef.current;

  async function send() {
    if (disabled || sendingRef.current) return;
    const text = [
      draftRef.current.trim(),
      !onSendFile && attachmentRef.current ? `Local attachment: ${attachmentRef.current} (file contents are not uploaded)` : null,
    ]
      .filter(Boolean)
      .join("\n");
    if (!hasContent) return;
    if (onSendFile) {
      sendingRef.current = true;
      try {
        await onSendFile(text, [...(fileInputRef.current?.files ?? [])]);
      } catch {
        return; // The owning chat reports the failure and keeps this draft.
      } finally {
        sendingRef.current = false;
      }
    } else onSend(text);
    draftRef.current = "";
    attachmentRef.current = "";
    if (fileInputRef.current) fileInputRef.current.value = "";
    // With the panel open on a phone, stay in the panel (no keyboard jump).
    if (!panelRef.current || !touchFirst()) inputRef.current?.focus();
  }
  function keydown(event: KeyboardEvent<HTMLTextAreaElement>) {
    if (event.key === "Enter" && !event.shiftKey && !event.nativeEvent.isComposing) {
      event.preventDefault();
      send();
    }
  }
  function attach(event: ChangeEvent<HTMLInputElement>) {
    const files = [...(event.currentTarget.files ?? [])];
    const media = files.filter((file) => /^(image|video)\//.test(file.type)).length;
    attachmentRef.current = files.length === 1 ? files[0].name
      : media === files.length ? `${files.length} photos and videos` : `${files.length} files`;
  }

  function openPanel() {
    panelMountedRef.current = true;
    panelRef.current = true;
    // Phones: the panel replaces the on-screen keyboard. Desktop: keep typing in the field.
    if (touchFirst()) inputRef.current?.blur();
    else inputRef.current?.focus();
  }
  function closePanel(focus = true) {
    panelRef.current = false;
    if (focus) inputRef.current?.focus();
  }
  // Insert at the caret (or over the selection) and keep the caret after the emoji.
  function insertEmoji(char: string) {
    const field = inputRef.current;
    const value = draftRef.current;
    const start = field?.selectionStart ?? value.length;
    const end = field?.selectionEnd ?? start;
    draftRef.current = value.slice(0, start) + char + value.slice(end);
    caret.current = start + char.length;
  }
  useLayoutEffect(() => {
    if (caret.current === null || !inputRef.current) return;
    inputRef.current.setSelectionRange(caret.current, caret.current);
    caret.current = null;
  });

  // The field grows with its text (up to its max height, then it scrolls), so a wrapped
  // line is never cut off.
  function fitField() {
    const field = inputRef.current;
    if (!field) return;
    field.style.height = "auto";
    field.style.height = `${field.scrollHeight}px`;
  }
  useLayoutEffect(fitField, [draftRef.current]);
  // The width changes too (Send slides in and out): re-fit when it does.
  useEffect(() => {
    const field = inputRef.current;
    if (!field) return;
    let width = field.getBoundingClientRect().width;
    const observer = new ResizeObserver(() => {
      const next = field.getBoundingClientRect().width;
      if (Math.abs(next - width) < 0.5) return;
      width = next;
      fitField();
    });
    observer.observe(field);
    return () => observer.disconnect();
  }, []);

  // Send appears/disappears with scale + fade; the field resizes with the slot (CSS).
  const shown = useRef(hasContent);
  useLayoutEffect(() => {
    if (shown.current === hasContent) return;
    shown.current = hasContent;
    const button = sendRef.current;
    if (!button || reducedMotion()) return;
    button.getAnimations().forEach((animation) => animation.cancel());
    if (hasContent)
      button.animate(
        { opacity: [0, 1], transform: ["scale(0.4)", "scale(1)"] },
        { duration: 200, easing: SPRING },
      );
    else
      button.animate(
        { opacity: [1, 0], transform: ["scale(1)", "scale(0.4)"], visibility: ["visible", "visible"] },
        { duration: 160, easing: "ease-in" },
      );
  }, [hasContent]);

  // Escape closes the panel from anywhere inside the composer.
  function wrapKeys(event: KeyboardEvent<HTMLDivElement>) {
    if (event.key === "Escape" && panelRef.current) {
      event.preventDefault();
      event.stopPropagation();
      closePanel();
    }
  }
  useEffect(() => {
    if (disabled && panelRef.current) closePanel(false);
  }, [disabled]);

  const panelOpen = panelRef.current;
  return (
    <div className="composer-wrap" data-component="MessageComposer" onKeyDown={wrapKeys}>
      {attachmentRef.current ? (
        <div className="attachment" data-component="MessageComposer">
          <span data-component="MessageComposer">{onSendFile ? "Attached" : "Local attachment"}: {attachmentRef.current}</span>
          <button
            type="button"
            aria-label="Remove attachment"
            onClick={() => {
              attachmentRef.current = "";
              if (fileInputRef.current) fileInputRef.current.value = "";
            }}
            data-component="MessageComposer"
          >
            Remove
          </button>
          <small data-component="MessageComposer">{onSendFile ? "Photos and videos are prepared and end-to-end encrypted on this device." : "File contents stay on your device."}</small>
        </div>
      ) : null}
      <form
        onSubmit={(event) => {
          event.preventDefault();
          send();
        }}
        className="composer"
        data-has-content={hasContent || undefined}
        data-component="MessageComposer"
      >
        <input
          ref={fileInputRef}
          type="file"
          multiple={!!onSendFile}
          aria-label={onSendFile ? "Choose an attachment" : "Choose a local attachment"}
          onChange={attach}
          disabled={disabled || sendingRef.current || !!attachLockedReason}
          className="file"
          data-component="MessageComposer"
        />
        <button
          type="button"
          aria-label={onSendFile ? "Attach a file" : "Attach a local file"}
          aria-disabled={attachLockedReason ? true : undefined}
          aria-describedby={attachLockedReason ? "composer-attach-hint" : undefined}
          title={attachLockedReason}
          onClick={() => {
            if (attachLockedReason) {
              attachHint.current = true;
              return;
            }
            fileInputRef.current?.click();
          }}
          disabled={disabled || sendingRef.current}
          className={["icon-button", attachLockedReason ? "locked" : ""].filter(Boolean).join(" ")}
          data-component="MessageComposer"
        >
          <Icon name="attachment"></Icon>
        </button>
        {attachLockedReason ? (
          <span id="composer-attach-hint" role="status" className={["attach-hint", attachHint.current ? "shown" : "sr-only"].join(" ")} data-component="MessageComposer">
            {attachLockedReason}
          </span>
        ) : null}
        <div className="input-wrap" data-component="MessageComposer">
          <textarea
            ref={inputRef}
            aria-label="Message"
            placeholder="Write a message…"
            rows={1}
            onKeyDown={keydown}
            disabled={disabled || sendingRef.current}
            value={draftRef.current}
            onInput={(event) => {
              draftRef.current = event.currentTarget.value;
            }}
            // Tapping the field brings the keyboard back in place of the panel.
            onPointerDown={(event) => {
              if (panelRef.current && event.pointerType !== "mouse") closePanel(false);
            }}
            data-component="MessageComposer"
          ></textarea>
          <button
            type="button"
            aria-label={panelOpen ? "Show keyboard" : "Show emoji and stickers"}
            aria-expanded={panelOpen}
            aria-controls={panelMountedRef.current ? panelId : undefined}
            onMouseDown={(event) => {
              // Desktop: keep the caret in the field while toggling.
              if (!touchFirst()) event.preventDefault();
            }}
            onClick={() => (panelOpen ? closePanel() : openPanel())}
            disabled={disabled || sendingRef.current}
            className="emoji"
            data-component="MessageComposer"
          >
            {panelOpen ? (
              <svg className="keyboard-icon" width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
                <rect x="2" y="5" width="20" height="14" rx="3" />
                <path d="M6 9h.01M10 9h.01M14 9h.01M18 9h.01M6 12.5h.01M10 12.5h.01M14 12.5h.01M18 12.5h.01M8 16h8" />
              </svg>
            ) : (
              <Icon name="emoji"></Icon>
            )}
          </button>
        </div>
        <div className="send-slot" data-component="MessageComposer">
          <button
            ref={sendRef}
            type="submit"
            aria-hidden={!hasContent || undefined}
            inert={!hasContent || undefined}
            tabIndex={hasContent ? undefined : -1}
            disabled={disabled || !hasContent || sendingRef.current}
            className="send"
            data-component="MessageComposer"
          >
            Send
          </button>
        </div>
      </form>
      <p className="hint" data-component="MessageComposer">
        Enter to send · Shift + Enter for a new line
      </p>
      {panelMountedRef.current ? (
        <div
          className="panel-reveal"
          data-open={panelOpen || undefined}
          inert={!panelOpen || undefined}
          aria-hidden={!panelOpen || undefined}
          style={{ transitionTimingFunction: easeInOut }}
          data-component="MessageComposer"
        >
          <div className="panel-clip" data-component="MessageComposer">
            <Suspense fallback={<div className="panel-loading" data-component="MessageComposer" />}>
              <EmojiPanel
                id={panelId}
                open={panelOpen}
                keepFocus={!touchFirst()}
                onEmoji={insertEmoji}
                onSticker={(sticker) => {
                  if (!disabled) onSticker?.(sticker);
                }}
              />
            </Suspense>
          </div>
        </div>
      ) : null}
    </div>
  );
}
