/**
 * Mounts the current call (full screen, incoming sheet or picture-in-picture) above every
 * section. The demo gets the simulated engine unless the real backend installed its own.
 */
import { useEffect } from "react";
import { useStore } from "#lib/store";
import { personById, demo } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import {
  acceptCall, callEngine, calls, declineCall, dismissCall, hangUp, installCallEngine, loadRelaySetting,
  minimizeCall, restoreCall, toggleMute,
} from "#lib/calls/state";
import { createDemoCallEngine } from "#lib/calls/demo";
import { REAL_BACKEND } from "#lib/backend";
import CallScreen from "./CallScreen";

let demoEngine: ReturnType<typeof createDemoCallEngine> | null = null;
/** The demo's incoming call for a chat (tests, `?call=incoming`). */
export function simulateIncomingCall(chatId: string) {
  demoEngine?.incoming(chatId);
}
export function ensureDemoCallEngine() {
  if (callEngine() || REAL_BACKEND) return;
  demoEngine = createDemoCallEngine();
  installCallEngine(demoEngine);
  loadRelaySetting();
}

export default function CallLayer() {
  useStore();
  useEffect(() => {
    ensureDemoCallEngine();
    const params = new URLSearchParams(location.search);
    if (params.get("call") === "incoming" && demoEngine) {
      const caller = params.get("caller");
      const chat = params.get("chat") ?? demo.conversations.find((c) => !c.group && (!caller || c.title === caller))?.id;
      if (chat) setTimeout(() => simulateIncomingCall(chat), 300);
    }
  }, []);
  useEffect(() => {
    document.documentElement.classList.toggle("call-open", !!calls.current && !calls.minimized);
    return () => document.documentElement.classList.remove("call-open");
  }, [!!calls.current, calls.minimized]);
  const call = calls.current;
  if (!call) return null;
  return (
    <CallScreen
      call={call}
      minimized={calls.minimized}
      avatar={avatarSrc(personById(call.personId))}
      onAccept={() => void acceptCall()}
      onDecline={() => void declineCall()}
      onHangUp={() => void hangUp()}
      onToggleMute={toggleMute}
      onMinimize={minimizeCall}
      onRestore={restoreCall}
      onDismiss={dismissCall}
    />
  );
}
