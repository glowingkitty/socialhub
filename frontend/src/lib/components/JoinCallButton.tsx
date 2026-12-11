/**
 * The group chat header's Join button while a group call runs that you're not in (docs/specs/
 * calls.md "Group calls"): a green pill with a pulsing dot, the call's kind and how many are in
 * it. Apple: `JoinCallButton` in `GroupCallViews.swift`.
 */
import CallIcon from "./CallIcons";
import type { RunningGroupCall } from "#lib/calls/state";
import "./CallScreen.css";
import "./GroupCallScreen.css";

export default function JoinCallButton({ call, title, onJoin }: { call: RunningGroupCall; title: string; onJoin(media: RunningGroupCall["media"]): void }) {
  const kind = call.media === "video" ? "video call" : "voice call";
  return (
    <button type="button" className="chat-join-call" data-testid="chat-join-call" data-component="JoinCallButton"
      aria-label={`Join the ${kind} in ${title}, ${call.count} ${call.count === 1 ? "person" : "people"} in it`}
      onClick={() => onJoin(call.media)}>
      <span className="call-pill-dot" aria-hidden="true" />
      <CallIcon name={call.media === "video" ? "video" : "phone"} size={18} />
      Join
    </button>
  );
}
