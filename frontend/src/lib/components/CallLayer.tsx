import { sendsFilesAsGuest } from "#lib/plan-limits";
import { useGuestAccount } from "#lib/backend/guest";
import { t } from "#lib/i18n";
/**
 * Mounts the current call (full screen or the incoming sheet) above every section, and the top
 * pill while it is minimised (CallPill.tsx). The demo gets the simulated engine unless the real backend installed its own.
 */
import { useEffect } from "react";
import { useStore } from "#lib/store";
import { personById, demo } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import {
  acceptCall, callEngine, calls, declineCall, dismissCall, hangUp, installCallEngine, loadRelaySetting,
  keepsReason, minimizeCall, screenShareSupport, switchCamera, toggleCamera, toggleMute, toggleScreen, transcribeCall,
} from "#lib/calls/state";
import { createDemoCallEngine, demoCallAnswer } from "#lib/calls/demo";
import { callEnded, leaveMessage, leaveMessageFromPrompt, leaveOffer } from "#lib/calls/leave-message";
import { REAL_BACKEND } from "#lib/backend";
import { pauseForCall } from "#lib/voice-session";
import CallScreen from "./CallScreen";
import GroupCallScreen from "./GroupCallScreen";
import { groupAvatar } from "#lib/group-chats";
import CallPill from "./CallPill";

let demoEngine: ReturnType<typeof createDemoCallEngine> | null = null;
/** The demo's incoming call for a chat (tests, `?call=incoming`). */
export function simulateIncomingCall(chatId: string, options?: { video?: boolean; screen?: boolean; transcribe?: number }) {
  demoEngine?.incoming(chatId, options);
}

// Test builds: ring an incoming demo call from a chat named `title` at any moment (a recording
// running meanwhile; tests/flows/chat-voice-background.spec.ts).
declare global { interface Window { __socialhubIncomingCall?: (title: string) => void } }
if (import.meta.env.VITE_SOCIALHUB_TEST && typeof window !== "undefined") {
  window.__socialhubIncomingCall = (title) => {
    const chat = demo.conversations.find((c) => !c.group && c.title === title);
    ensureDemoCallEngine();
    if (chat) simulateIncomingCall(chat.id);
  };
}
export function ensureDemoCallEngine() {
  if (callEngine() || REAL_BACKEND) return;
  demoEngine = createDemoCallEngine();
  installCallEngine(demoEngine);
  loadRelaySetting();
}

export default function CallLayer() {
  useStore();
  const guest = useGuestAccount();
  const signup = guest && !sendsFilesAsGuest() ? () => guest("signup", { reason: t("chats.attachLockedGuest") }) : undefined;
  useEffect(() => {
    ensureDemoCallEngine();
    const params = new URLSearchParams(location.search);
    // "Leave a message" tests and proofs: the simulated people don't answer, decline or are busy.
    const answer = params.get("callAnswer");
    if (answer === "never" || answer === "decline" || answer === "busy" || answer === "unreachable") demoCallAnswer.mode = answer;
    if (params.get("call") === "incoming" && demoEngine) {
      const caller = params.get("caller");
      // `&chat=<id>` may name a group chat: the incoming group call sheet (demo-group.ts).
      const chat = params.get("chat") ?? demo.conversations.find((c) => !c.group && (!caller || c.title === caller))?.id;
      const options = { video: params.get("video") === "1", screen: params.get("screen") === "1", transcribe: Number(params.get("transcribe")) || 0,
        ...(params.has("peercap") ? { peerCap: Number(params.get("peercap")) || 0 } : {}) };
      if (chat) setTimeout(() => simulateIncomingCall(chat, options), 300);
    }
  }, []);
  useEffect(() => {
    document.documentElement.classList.toggle("call-open", !!calls.current && !calls.minimized);
    return () => document.documentElement.classList.remove("call-open");
  }, [!!calls.current, calls.minimized]);
  // A call rings in while a voice message is being recorded: the recording pauses at once.
  const ringing = calls.current?.phase === "incoming";
  useEffect(() => { if (ringing) pauseForCall(); }, [ringing]);
  const call = calls.current;
  // An ended call has no screen: it closes at once. A call the network kept from connecting, or
  // one that could not start (guest minutes, not met, no microphone), keeps its reason.
  const closing = !!call && call.phase === "ended" && !keepsReason(call);
  useEffect(() => { if (call && closing) callEnded(call); }, [call?.id, closing]);
  useEffect(() => { if (call && !closing && leaveOffer.current) leaveOffer.current = null; }, [call?.id, closing]);
  const offer = leaveOffer.current;
  const prompt = offer ? (
    <div className="call-leave-prompt" data-component="CallLayer">
      <button type="button" className="call-leave-message" data-kind={offer.kind} onClick={() => void leaveMessageFromPrompt(signup)}>
        <span>{offer.kind === "video" ? t("calls.recordVideoMessage") : t("calls.leaveVoiceMessage")}</span>
      </button>
      <button type="button" className="call-leave-dismiss" aria-label={t("common.close")} onClick={() => { leaveOffer.current = null; }}>×</button>
    </div>
  ) : null;
  if (!call || closing) return prompt;
  if (calls.minimized) return <CallPill />;
  if (call.group) {
    const chat = demo.conversations.find((c) => c.id === call.chatId);
    return (
      <GroupCallScreen
        call={call as typeof call & { group: NonNullable<typeof call.group> }}
        groupAvatar={chat ? groupAvatar(chat) : avatarSrc(personById(call.personId))}
        avatarOf={(personId) => avatarSrc(personById(personId))}
        onAccept={(video) => void acceptCall(video)}
        onDecline={() => void declineCall()}
        onHangUp={() => void hangUp()}
        onToggleMute={toggleMute}
        onToggleCamera={() => void toggleCamera()}
        onSwitchCamera={() => void switchCamera()}
        onMinimize={minimizeCall}
        onDismiss={dismissCall}
        onTranscribe={transcribeCall}
        onLeaveMessage={() => void leaveMessage(call, signup)}
      />
    );
  }
  return (
    <CallScreen
      call={call}
      avatar={avatarSrc(personById(call.personId))}
      screenShare={screenShareSupport()}
      onAccept={(video) => void acceptCall(video)}
      onDecline={() => void declineCall()}
      onHangUp={() => void hangUp()}
      onToggleMute={toggleMute}
      onToggleCamera={() => void toggleCamera()}
      onSwitchCamera={() => void switchCamera()}
      onToggleScreen={() => void toggleScreen()}
      onTranscribe={transcribeCall}
      onMinimize={minimizeCall}
      onDismiss={dismissCall}
      onLeaveMessage={() => void leaveMessage(call, signup)}
    />
  );
}
