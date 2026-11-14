import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./MessageComposer.css";
import Icon from "./Icon";
interface Props {
  onSend: (text: string) => void;
  disabled?: boolean;
}
export default function MessageComposer(props: Props) {
  useStore();
  const { onSend, disabled = false } = props;
  let draftRef = useLocalValue("");
  let attachmentRef = useLocalValue("");
  let fileInputRef = useLocalValue<HTMLInputElement>(undefined);
  let inputRef = useLocalValue<HTMLTextAreaElement>(undefined);
  function send() {
    const text = [
      draftRef.current.trim(),
      attachmentRef.current
        ? `Local attachment: ${attachmentRef.current} (file contents are not uploaded)`
        : null,
    ]
      .filter(Boolean)
      .join("\n");
    if (!text || disabled) return;
    onSend(text);
    draftRef.current = "";
    attachmentRef.current = "";
    if (fileInputRef.current) fileInputRef.current.value = "";
    inputRef.current?.focus();
  }
  function keydown(event: KeyboardEvent<HTMLTextAreaElement>) {
    if (
      event.key === "Enter" &&
      !event.shiftKey &&
      !event.nativeEvent.isComposing
    ) {
      event.preventDefault();
      send();
    }
  }
  function attach(event: ChangeEvent<HTMLInputElement>) {
    const files = (event.currentTarget as HTMLInputElement).files;
    attachmentRef.current = files?.[0]?.name ?? "";
  }
  return (
    <>
      <div
        className={["composer-wrap"].filter(Boolean).join(" ")}
        data-component="MessageComposer"
      >
        {attachmentRef.current ? (
          <>
            <div
              className={["attachment"].filter(Boolean).join(" ")}
              data-component="MessageComposer"
            >
              <span data-component="MessageComposer">
                Local attachment: {attachmentRef.current}
              </span>
              <button
                aria-label={"Remove attachment"}
                onClick={() => {
                  attachmentRef.current = "";
                  if (fileInputRef.current) fileInputRef.current.value = "";
                }}
                data-component="MessageComposer"
              >
                Remove
              </button>
              <small data-component="MessageComposer">
                File contents stay on your device.
              </small>
            </div>
          </>
        ) : null}
        <form
          onSubmit={(event) => {
            event.preventDefault();
            send();
          }}
          className={["composer"].filter(Boolean).join(" ")}
          data-component="MessageComposer"
        >
          <input
            ref={(element) => {
              fileInputRef.current = element!;
            }}
            type={"file"}
            aria-label={"Choose a local attachment"}
            onChange={attach}
            disabled={disabled}
            className={["file"].filter(Boolean).join(" ")}
            data-component="MessageComposer"
          />
          <button
            type={"button"}
            aria-label={"Attach a local file"}
            onClick={() => fileInputRef.current?.click()}
            disabled={disabled}
            className={["icon-button"].filter(Boolean).join(" ")}
            data-component="MessageComposer"
          >
            <Icon name={"attachment"}></Icon>
          </button>
          <div
            className={["input-wrap"].filter(Boolean).join(" ")}
            data-component="MessageComposer"
          >
            <textarea
              ref={(element) => {
                inputRef.current = element!;
              }}
              aria-label={"Message"}
              placeholder={"Write a message…"}
              rows={1}
              onKeyDown={keydown}
              disabled={disabled}
              value={draftRef.current}
              onInput={(event) => {
                draftRef.current = event.currentTarget.value;
              }}
              data-component="MessageComposer"
            ></textarea>
            <button
              type={"button"}
              aria-label={"Insert smiling emoji"}
              onClick={() => {
                draftRef.current += " 😊";
                inputRef.current?.focus();
              }}
              disabled={disabled}
              className={["emoji"].filter(Boolean).join(" ")}
              data-component="MessageComposer"
            >
              <Icon name={"emoji"}></Icon>
            </button>
          </div>
          <button
            type={"submit"}
            disabled={
              disabled || (!draftRef.current.trim() && !attachmentRef.current)
            }
            className={["send"].filter(Boolean).join(" ")}
            data-component="MessageComposer"
          >
            Send
          </button>
        </form>
        <p
          className={["hint"].filter(Boolean).join(" ")}
          data-component="MessageComposer"
        >
          Enter to send · Shift + Enter for a new line
        </p>
      </div>
    </>
  );
}
