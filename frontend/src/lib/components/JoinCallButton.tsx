/**
 * The group chat header's Join button while a group call runs that you're not in (docs/specs/
 * calls.md "Group calls"): a green pill with a pulsing dot, the call's kind and how many are in
 * it. Apple: `JoinCallButton` in `GroupCallViews.swift`.
 */
import { t } from "#lib/i18n";
import CallIcon from "./CallIcons";
import type { RunningGroupCall } from "#lib/calls/state";
import "./CallScreen.css";
import "./GroupCallScreen.css";

export default function JoinCallButton({ call, title, onJoin }: { call: RunningGroupCall; title: string; onJoin(media: RunningGroupCall["media"]): void }) {
  const kind = call.media === "video" ? t("notifications.callMediaVideo") : t("notifications.callMediaVoice");
  return (
    <button type="button" className="chat-join-call" data-testid="chat-join-call" data-component="JoinCallButton"
      aria-label={t("calls.groupJoinPillA11y", { title, media: kind, count: call.count })}
      onClick={() => onJoin(call.media)}>
      <span className="call-pill-dot" aria-hidden="true" />
      <CallIcon name={call.media === "video" ? "video" : "phone"} size={18} />
      {t("calls.groupJoin")}
    </button>
  );
}
