import { events, record as recordDiagnostic, recordRTC } from "#lib/diagnostics/log";
/**
 * Calls for accounts (docs/specs/calls.md): WebRTC peer to peer (or through the TURN relay)
 * with every audio and video frame encrypted end to end in `frame-worker.ts`.
 *
 * Every call negotiates three transceivers in a fixed order: audio, camera, screen (VP8 only, so
 * every client knows the clear header size). Turning the camera or the screen on or off swaps the
 * sender's track (`replaceTrack`): a voice call becomes a video call without renegotiating, and
 * nothing unencrypted is ever sent. Encoder limits adapt to the bandwidth the connection reports.
 *
 * Thin browser glue only: the shared Rust core (through `core()`) starts calls, seals and opens
 * every signal with the chat's MLS-derived call key, and derives the media key material and the
 * security code. The server relays opaque envelopes; it never sees SDP or candidates.
 *
 * Signals: `offer`/`answer` {sdp}, `candidate` {candidate}, `ringing`, `accept`, `decline`,
 * `busy`, `hangup`, `media` {muted, camera, screen}. Each carries `from` (the sender's participant
 * id, `account:join`) and, when meant for one device, `to`.
 */
import { t } from "#lib/i18n";
import { calls, keepsEndedScreen, NETWORK_ENDS, type CallEnd, type CallEngine, type CallMedia, type CallView, ENDED_SCREEN_MS } from "./state";
import { connectTone, endTone, startTone, stopTone } from "./ringtone";
import { canRequest, newSectionId, toggleAction, transcribeIdle, transcribeStep, type TranscribeEvent } from "./transcribe";
import { browserCap, CallTranscriptRun, wireSections } from "./call-transcriber";
import { createGroupCalls, type GroupCallRecord } from "./group";
import { selectedIcePair } from "./ice-stats";

type Core = <T = unknown>(op: string, args?: object) => Promise<T>;
export interface EngineDeps {
  core: Core;
  /** This account's id (server id). */
  self(): string | null;
  /**
   * A chat's title, other person (app person id) and whether it runs on the hybrid post-quantum
   * suite (the core's chat list), or null when unknown.
   */
  chat(chatId: string): { title: string; personId: string; postQuantum?: boolean; group?: boolean } | null;
  /** An account's app person id and name (group call participants). */
  member?(accountId: string): { personId: string; name: string };
  /** Reload a chat's messages (the call's history lines). */
  refreshChat(chatId: string): Promise<void>;
  /** A short notice (errors that are not shown on the call screen). */
  notify(text: string): void;
}
interface IceServer { urls: string | string[]; username?: string; credential?: string }
interface Started { id: string; epoch_id: string; participant: string; ice_servers: IceServer[]; relay_required: boolean; video_allowed?: boolean; ring_seconds: number }
interface LiveCall {
  id: string; kind?: "direct" | "group"; conversation_id: string; caller_id: string; media: string; state: "ringing" | "answered" | "ended";
  answered_by: string | null; relay_required: boolean; video_allowed?: boolean; ring_seconds: number; created_at: string;
}
interface Opened { seq: number; call_id: string; conversation_id: string; epoch_id: string; sender_id: string; signal: Signal }
interface Signal {
  kind: string; from: string; to?: string; sdp?: string; candidate?: RTCIceCandidateInit;
  muted?: boolean; camera?: boolean; screen?: boolean; media?: string;
  /** `hangup` before the call connected: `network` when this side couldn't reach the other. */
  reason?: "network";
  /** `transcribe` (transcribe.ts): request, allow, decline, active, paused or stop, for a section;
   *  `cap` says what the sending device can do (`level`, `power`) for the election. */
  state?: "request" | "allow" | "decline" | "active" | "paused" | "stop" | "cap"; section?: string; requester?: string; level?: number; power?: number;
}
interface Poll { cursor: number; signals: Opened[]; calls: LiveCall[]; dropped: number }

interface Session {
  view: CallView;
  role: "caller" | "callee";
  epoch: string;
  me: string;
  peer: string | null;
  callerId: string;
  pc: RTCPeerConnection | null;
  mic: MediaStream | null;
  camera: MediaStreamTrack | null;
  screen: MediaStreamTrack | null;
  senders: { audio: RTCRtpSender | null; camera: RTCRtpSender | null; screen: RTCRtpSender | null };
  remote: HTMLAudioElement | null;
  offer: Signal | null;
  /** Candidates that arrived before the peer description or before the peer was known. */
  candidates: { from: string; candidate: RTCIceCandidateInit }[];
  /** Own candidates waiting for the answer to be sent first (callee). */
  outgoing: RTCIceCandidateInit[];
  answerSent: boolean;
  ringTimer?: ReturnType<typeof setTimeout>;
  disconnectTimer?: ReturnType<typeof setTimeout>;
  adaptTimer?: ReturnType<typeof setInterval>;
  /** Started when the call is answered: no media path by then ends it with a network reason. */
  connectTimer?: ReturnType<typeof setTimeout>;
  /** Only relay candidates are allowed, how many this device gathered, and whether gathering ended. */
  relayOnly?: boolean;
  relayCandidates: number;
  gathered: boolean;
  /** Bandwidth level the encoders are set for (0 good, 1 poor, 2 very poor). */
  level: number;
  keysFor: Set<string>;
  recorded: boolean;
  startedRecorded: boolean;
  startedLine?: Promise<void>;
  /** This device's part of the call's transcript (docs/specs/voice-transcription.md "D. Calls"). */
  run?: CallTranscriptRun;
}

/** End-to-end encryption needs encoded transforms; without them nothing is sent. */
export function transformSupport(): "script" | "streams" | null {
  if (typeof window === "undefined" || typeof RTCPeerConnection === "undefined") return null;
  if ("RTCRtpScriptTransform" in window) return "script";
  if ("createEncodedStreams" in RTCRtpSender.prototype) return "streams";
  return null;
}
const support = transformSupport();
/** An answered call that finds no media path within this long ends with a network reason. */
export const CONNECT_SECONDS = 20;
const TEST = import.meta.env.VITE_SOCIALHUB_TEST === "1" || import.meta.env.VITE_SOCIALHUB_CALL_TEST === "1";

/** The DTLS fingerprint of an SDP (both go into the security code). */
export function fingerprint(sdp: string | undefined): string | null {
  const m = sdp?.match(/^a=fingerprint:\S+ ([0-9A-Fa-f:]+)\s*$/m);
  return m ? m[1].toUpperCase() : null;
}

/**
 * Encoder limits per bandwidth level (0 good, 1 poor, 2 very poor). The camera trades resolution
 * and frame rate for smoothness; a shared screen keeps its resolution (text stays readable) and
 * lowers the frame rate instead. Apple: `CallVideoLevels` (same numbers).
 */
export const VIDEO_LEVELS = {
  camera: [
    { maxBitrate: 1_200_000, scaleResolutionDownBy: 1, maxFramerate: 30 },
    { maxBitrate: 450_000, scaleResolutionDownBy: 2, maxFramerate: 24 },
    { maxBitrate: 180_000, scaleResolutionDownBy: 4, maxFramerate: 15 },
  ],
  screen: [
    { maxBitrate: 1_500_000, scaleResolutionDownBy: 1, maxFramerate: 15 },
    { maxBitrate: 700_000, scaleResolutionDownBy: 1, maxFramerate: 8 },
    { maxBitrate: 300_000, scaleResolutionDownBy: 1.5, maxFramerate: 4 },
  ],
} as const;
/** The bandwidth level for an available outgoing bitrate (bits per second). */
export function bandwidthLevel(available: number | undefined): number {
  if (!available) return 0;
  if (available >= 700_000) return 0;
  if (available >= 280_000) return 1;
  return 2;
}

export function createCallEngine(deps: EngineDeps): CallEngine & { wake(): void; stop(): void } {
  let session: Session | null = null;
  let cursor = 0;
  let pollTimer: ReturnType<typeof setTimeout> | undefined;
  let polling = false;
  let stopped = false;
  /** Calls this device has already shown, answered, declined or ignored. */
  const handled = new Set<string>();
  /** Signals for calls that are not the current one (an offer before its call shows up). */
  const early = new Map<string, Opened[]>();
  let worker: Worker | null = null;
  const taps: { participant: string; kind: string; frameType: string | null; frame: string }[] = [];
  const countWaiters: ((counts: Record<string, number>) => void)[] = [];
  /** Test builds read it: each history line send (outcome, attempt, error). */
  const records: { outcome: string; attempt: number; error: string | null }[] = [];

  /** Group calls (mesh, group.ts): their signals and calls go there; actions delegate to it. */
  const group = createGroupCalls({
    core: deps.core,
    group: (chatId) => {
      const chat = deps.chat(chatId);
      return chat?.group ? { title: chat.title } : null;
    },
    member: (account) => deps.member?.(account) ?? { personId: account, name: "Someone" },
    self: () => selfId(),
    refreshChat: deps.refreshChat,
    notify: deps.notify,
    frames: () => frames(),
    support,
    busy: () => !!session && session.view.phase !== "ended",
    wake: () => schedule(0),
  });
  const isGroupChat = (chatId: string) => deps.chat(chatId)?.group === true;

  function frames(): Worker {
    if (!worker) {
      worker = new Worker(new URL("./frame-worker.ts", import.meta.url), { type: "module", name: "socialhub-call-frames" });
      worker.onmessage = (event) => {
        if (event.data?.type === "tap") {
          const bytes = new Uint8Array(event.data.frame as ArrayBuffer);
          let text = "";
          for (const b of bytes) text += String.fromCharCode(b);
          taps.push({ participant: event.data.participant, kind: event.data.kind, frameType: event.data.frameType ?? null, frame: btoa(text) });
        } else if (event.data?.type === "counts") {
          for (const resolve of countWaiters.splice(0)) resolve(event.data.counts);
        }
      };
    }
    return worker;
  }
  if (TEST && typeof window !== "undefined") {
    (window as unknown as Record<string, unknown>).__socialhubCalls = {
      tap: (count: number) => frames().postMessage({ type: "tap", count }),
      records,
      /** Test builds only: frames encrypted, decrypted or dropped, by direction, kind and type. */
      counts: () => new Promise<Record<string, number>>((resolve) => { countWaiters.push(resolve); frames().postMessage({ type: "counts" }); }),
      taps,
      session: () => session && { id: session.view.id, chat: session.view.chatId, epoch: session.epoch, me: session.me, peer: session.peer, level: session.level },
      stats: async () => {
        const report = await session?.pc?.getStats();
        const out: Record<string, unknown>[] = [];
        report?.forEach((entry) => out.push({ ...entry }));
        return out;
      },
      sdp: () => ({ local: session?.pc?.localDescription?.sdp, remote: session?.pc?.remoteDescription?.sdp }),
      /** Test builds only: both participants' key material, to check wire frames against the Rust reference. */
      keys: async () => {
        const s = session;
        if (!s?.peer) return null;
        const r = await deps.core<{ media: Record<string, string>; post_quantum?: boolean }>("call_keys", { chat_id: s.view.chatId, call_id: s.view.id, epoch_id: s.epoch, participants: [s.me, s.peer] });
        return { me: s.me, peer: s.peer, media: r.media };
      },
      /** Test builds only: what the encoders are set to. */
      encodings: () => ({
        camera: session?.senders.camera?.getParameters().encodings?.[0] ?? null,
        screen: session?.senders.screen?.getParameters().encodings?.[0] ?? null,
      }),
      /** Test builds only: apply a bandwidth level as if the connection reported it. */
      adapt: (available: number) => session && adaptTo(session, bandwidthLevel(available)),
      /** Test builds only: the group call's mesh, one connection's stats, every participant's keys. */
      group: () => group.debug(),
      groupStats: (peer: string) => group.stats(peer),
      groupKeys: () => group.keys(),
    };
  }

  // ---- polling -----------------------------------------------------------------------------
  function interval() {
    if (group.active()) return 1000;
    if (session && session.view.phase !== "ended") return session.view.phase === "active" ? 1500 : 500;
    return document.visibilityState === "visible" ? 3000 : 15000;
  }
  function schedule(ms = interval()) {
    if (stopped) return;
    if (pollTimer) clearTimeout(pollTimer);
    pollTimer = setTimeout(() => void poll(), ms);
  }
  async function poll() {
    if (polling || stopped) return;
    polling = true;
    try {
      const r = await deps.core<Poll>("call_poll", { after: cursor, wait: 0 });
      cursor = Math.max(cursor, r.cursor ?? 0);
      const all = r.calls ?? [];
      const groupCalls = all.filter((c) => c.kind === "group") as unknown as GroupCallRecord[];
      const groupIds = new Set(groupCalls.map((c) => c.id));
      for (const s of r.signals) {
        if (groupIds.has(s.call_id) || group.owns(s.call_id)) await group.onSignal(s);
        else await onSignal(s);
      }
      await onCalls(all.filter((c) => c.kind !== "group"));
      await group.onCalls(groupCalls);
    } catch {
      /* Offline for a moment: try again on the next tick. */
    } finally {
      polling = false;
      schedule();
    }
  }
  const onVisible = () => schedule(0);
  document.addEventListener("visibilitychange", onVisible);
  schedule(0);

  // ---- helpers -----------------------------------------------------------------------------
  const send = (s: Session, signal: Omit<Signal, "from">) =>
    deps.core("call_signal", { chat_id: s.view.chatId, call_id: s.view.id, epoch_id: s.epoch, signal: { ...signal, from: s.me } });
  const setState = (callId: string, state: "answered" | "ended", reason?: string) =>
    deps.core("call_state", { call_id: callId, state, ...(reason ? { reason } : {}) });

  function view(id: string, chatId: string, direction: CallView["direction"], phase: CallView["phase"], media: CallMedia): CallView | null {
    const chat = deps.chat(chatId);
    if (!chat) return null;
    return {
      id, chatId, personId: chat.personId, title: chat.title, direction, media, phase, startedAt: null, muted: false, relayed: null, code: null, ended: null,
      camera: false, facing: "user", canSwitch: false, screen: false, remoteCamera: false, remoteScreen: false, remoteMuted: false, videoAllowed: false,
      streams: { local: null, camera: null, screen: null }, postQuantum: chat.postQuantum === true,
    };
  }
  function newSession(v: CallView, role: Session["role"], extra: Partial<Session>): Session {
    return {
      view: v, role, epoch: "", me: "", peer: null, callerId: "", pc: null, mic: null, camera: null, screen: null,
      senders: { audio: null, camera: null, screen: null }, remote: null, offer: null, candidates: [], outgoing: [], answerSent: role === "caller",
      level: 0, keysFor: new Set(), recorded: true, startedRecorded: false, relayCandidates: 0, gathered: false, ...extra,
    };
  }
  const phases = ["calling", "ringing", "incoming", "connecting", "active", "ended"];
  function show(s: Session) {
    recordDiagnostic(events.call, 1, phases.indexOf(s.view.phase) + 1);
    session = s;
    calls.current = s.view;
    calls.minimized = false;
  }
  /** Put the current view's changes on screen (the store tracks the object it was given). */
  function update(change: Partial<CallView>) {
    if (!session) return;
    if (change.phase && change.phase !== session.view.phase) recordDiagnostic(events.call, 1, phases.indexOf(change.phase) + 1);
    Object.assign(session.view, change);
    if (calls.current?.id === session.view.id) Object.assign(calls.current, change);
  }

  async function keys(s: Session) {
    if (!s.peer) return;
    // Receivers attached before the peer was known decrypt with this participant's key.
    frames().postMessage({ type: "peer", participant: s.peer });
    const wanted = [s.me, s.peer].filter((p) => !s.keysFor.has(p));
    if (!wanted.length) return;
    const r = await deps.core<{ media: Record<string, string>; post_quantum?: boolean }>("call_keys", {
      chat_id: s.view.chatId, call_id: s.view.id, epoch_id: s.epoch, participants: wanted,
    });
    for (const p of wanted) {
      const material = Uint8Array.from(atob(r.media[p]), (c) => c.charCodeAt(0)).buffer;
      frames().postMessage({ type: "key", participant: p, index: 0, material }, [material]);
      s.keysFor.add(p);
    }
    if (session === s && s.view.postQuantum !== (r.post_quantum === true)) update({ postQuantum: r.post_quantum === true });
  }
  async function securityCode(s: Session) {
    const local = fingerprint(s.pc?.localDescription?.sdp);
    const remote = fingerprint(s.pc?.remoteDescription?.sdp);
    if (!local || !remote || !s.peer) return;
    const r = await deps.core<{ code: { emoji: string[]; names: string[] }; post_quantum?: boolean }>("call_keys", {
      chat_id: s.view.chatId, call_id: s.view.id, epoch_id: s.epoch, participants: [], fingerprints: [local, remote],
    });
    if (session === s) update({ code: { emoji: r.code.emoji, names: r.code.names }, postQuantum: r.post_quantum === true });
  }
  async function selectedPair(s: Session) {
    const report = await s.pc?.getStats().catch(() => null);
    if (!report) return null;
    const { pair, type } = selectedIcePair(report);
    if (pair) recordRTC(pair, type);
    return { pair, type };
    return { pair, type };
  }
  async function relayed(s: Session) {
    const found = await selectedPair(s);
    if (session === s && found?.type) update({ relayed: found.type === "relay" });
  }

  function attachSender(sender: RTCRtpSender, kind: "audio" | "video", s: Session) {
    const options = { direction: "send", participant: s.me, kind };
    if (support === "script") sender.transform = new RTCRtpScriptTransform(frames(), options);
    else {
      const { readable, writable } = (sender as unknown as { createEncodedStreams(): { readable: ReadableStream; writable: WritableStream } }).createEncodedStreams();
      frames().postMessage({ type: "stream", ...options, readable, writable }, [readable as unknown as Transferable, writable as unknown as Transferable]);
    }
  }
  /** Receivers that already decrypt (each gets one transform). */
  const receiving = new WeakSet<RTCRtpReceiver>();
  /** Decryption for a receiver. Attached when the transceivers are wired, before any frame
   *  arrives: Chromium ignores a transform set on an existing receiver during negotiation (the
   *  caller's `ontrack`), which would play the ciphertext. An empty participant means "the peer",
   *  which the worker learns once the answer names it. */
  function attachReceiver(receiver: RTCRtpReceiver, s: Session) {
    if (receiving.has(receiver)) return;
    receiving.add(receiver);
    const options = { direction: "receive", participant: s.peer ?? "", kind: receiver.track.kind };
    if (support === "script") receiver.transform = new RTCRtpScriptTransform(frames(), options);
    else {
      const { readable, writable } = (receiver as unknown as { createEncodedStreams(): { readable: ReadableStream; writable: WritableStream } }).createEncodedStreams();
      frames().postMessage({ type: "stream", ...options, readable, writable }, [readable as unknown as Transferable, writable as unknown as Transferable]);
    }
  }
  /** VP8 only (and its retransmissions): the frame format's clear header is known for VP8. */
  function preferVp8(transceiver: RTCRtpTransceiver) {
    const codecs = RTCRtpReceiver.getCapabilities?.("video")?.codecs ?? [];
    const vp8 = codecs.filter((c) => /video\/(vp8|rtx)$/i.test(c.mimeType));
    if (vp8.some((c) => /vp8/i.test(c.mimeType))) {
      try {
        transceiver.setCodecPreferences(vp8);
      } catch {
        /* Older browsers: VP8 is their default anyway. */
      }
    }
  }
  async function tune(sender: RTCRtpSender | null, which: "camera" | "screen", level: number) {
    if (!sender?.track) return;
    const params = sender.getParameters();
    if (!params.encodings?.length) params.encodings = [{}];
    Object.assign(params.encodings[0], VIDEO_LEVELS[which][level]);
    (params as RTCRtpSendParameters & { degradationPreference?: string }).degradationPreference = which === "screen" ? "maintain-resolution" : "balanced";
    await sender.setParameters(params).catch(() => {});
  }
  async function adaptTo(s: Session, level: number) {
    if (level === s.level) return;
    s.level = level;
    await tune(s.senders.camera, "camera", level);
    await tune(s.senders.screen, "screen", level);
  }
  function startAdapting(s: Session) {
    if (s.adaptTimer) clearInterval(s.adaptTimer);
    s.adaptTimer = setInterval(async () => {
      if (session !== s || s.view.phase !== "active") return;
      const found = await selectedPair(s);
      if (s.camera || s.screen) await adaptTo(s, bandwidthLevel(found?.pair?.availableOutgoingBitrate));
    }, 4000);
  }

  async function microphone(): Promise<MediaStream | null> {
    try {
      return await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true }, video: false });
    } catch {
      return null;
    }
  }
  async function cameraTrack(facing: "user" | "environment", deviceId?: string): Promise<MediaStreamTrack | null> {
    try {
      const stream = await navigator.mediaDevices.getUserMedia({
        audio: false,
        video: deviceId
          ? { deviceId: { exact: deviceId }, width: { ideal: 1280 }, height: { ideal: 720 }, frameRate: { ideal: 30 } }
          : { facingMode: { ideal: facing }, width: { ideal: 1280 }, height: { ideal: 720 }, frameRate: { ideal: 30 } },
      });
      return stream.getVideoTracks()[0] ?? null;
    } catch {
      return null;
    }
  }
  async function cameras() {
    const devices = await navigator.mediaDevices.enumerateDevices().catch(() => []);
    return devices.filter((d) => d.kind === "videoinput");
  }
  function sendMedia(s: Session) {
    if (!s.peer || s.view.phase === "ended") return;
    void send(s, { kind: "media", to: s.peer, muted: s.view.muted, camera: !!s.camera, screen: !!s.screen }).catch(() => {});
  }

  /** What a hang up from the other side means here. */
  function hangupEnd(s: Session, sig: Signal): CallEnd {
    if (s.view.phase === "active") return "completed";
    if (sig.reason !== "network") return "cancelled";
    // Their side gave up first, but this device never found a relay route: the cause is here.
    return networkEnd(s);
  }
  /** Which network reason fits a call that never connected: no relay route here, or none to them. */
  function networkEnd(s: Session): CallEnd {
    return s.relayOnly && s.relayCandidates === 0 ? "network_server" : "network_peer";
  }
  /** The call was answered: it now has CONNECT_SECONDS to find a media path. */
  function connecting(s: Session) {
    if (s.view.phase !== "active" && s.view.phase !== "connecting") update({ phase: "connecting" });
    if (s.connectTimer || s.view.phase === "active") return;
    s.connectTimer = setTimeout(() => {
      if (session === s && s.view.phase === "connecting") void finish(s, networkEnd(s), true);
    }, CONNECT_SECONDS * 1000);
    // Gathering already ended without any relay route: nothing will connect.
    if (s.gathered && s.relayOnly && s.relayCandidates === 0) void finish(s, "network_server", true);
  }
  function connection(s: Session, servers: IceServer[], relay: boolean): RTCPeerConnection {
    const config: RTCConfiguration & { encodedInsertableStreams?: boolean } = {
      iceServers: servers,
      // Only relay candidates leave this device: the other side never learns its address.
      iceTransportPolicy: relay ? "relay" : "all",
      bundlePolicy: "max-bundle",
    };
    if (support === "streams") config.encodedInsertableStreams = true;
    const pc = new RTCPeerConnection(config);
    s.relayOnly = relay;
    pc.onicegatheringstatechange = () => {
      if (pc.iceGatheringState !== "complete" || session !== s) return;
      s.gathered = true;
      // The relay can't be reached from here (blocked port, no network): say so once answered.
      if (s.relayOnly && s.relayCandidates === 0 && s.view.phase === "connecting") void finish(s, "network_server", true);
    };
    pc.onicecandidate = (event) => {
      if (!event.candidate || session !== s) return;
      if (event.candidate.type === "relay" || / typ relay /.test(event.candidate.candidate)) s.relayCandidates += 1;
      const candidate = event.candidate.toJSON();
      if (s.role === "callee" && !s.answerSent) s.outgoing.push(candidate);
      else void send(s, { kind: "candidate", candidate, ...(s.peer ? { to: s.peer } : {}) }).catch(() => {});
    };
    pc.ontrack = (event) => {
      attachReceiver(event.receiver, s);
      // Fixed order: audio, camera, screen.
      const index = pc.getTransceivers().indexOf(event.transceiver);
      if (event.track.kind === "audio") {
        const el = s.remote ?? new Audio();
        el.autoplay = true;
        el.srcObject = new MediaStream([event.track]);
        s.remote = el;
        void el.play().catch(() => {});
      } else if (index === 2) {
        update({ streams: { ...s.view.streams, screen: new MediaStream([event.track]) } });
      } else {
        update({ streams: { ...s.view.streams, camera: new MediaStream([event.track]) } });
      }
    };
    pc.onsignalingstatechange = () => recordDiagnostic(events.call, 2, ["stable", "have-local-offer", "have-remote-offer", "have-local-pranswer", "have-remote-pranswer", "closed"].indexOf(pc.signalingState) + 1);
    pc.oniceconnectionstatechange = () => recordDiagnostic(events.call, 3, ["new", "checking", "connected", "completed", "disconnected", "failed", "closed"].indexOf(pc.iceConnectionState) + 1);
    pc.onconnectionstatechange = () => {
      recordDiagnostic(events.call, 4, ["new", "connecting", "connected", "disconnected", "failed", "closed"].indexOf(pc.connectionState) + 1);
      if (session !== s) return;
      if (pc.connectionState === "connected") {
        if (s.disconnectTimer) clearTimeout(s.disconnectTimer);
        if (s.connectTimer) clearTimeout(s.connectTimer);
        if (s.view.phase !== "active") {
          connectTone();
          update({ phase: "active", startedAt: Date.now(), me: s.me, canTranscribe: false, transcribe: transcribeIdle([s.me, ...(s.peer ? [s.peer] : [])]) });
          void announceCap(s);
          void securityCode(s).catch(() => {});
          sendMedia(s);
          startAdapting(s);
          void recordStarted(s);
        }
        void relayed(s);
      } else if (pc.connectionState === "failed") {
        // Never connected: the network kept the devices apart; a running call that drops: failed.
        void finish(s, s.view.phase === "active" ? "failed" : networkEnd(s), true);
      } else if (pc.connectionState === "disconnected") {
        if (s.disconnectTimer) clearTimeout(s.disconnectTimer);
        s.disconnectTimer = setTimeout(() => { if (pc.connectionState !== "connected") void finish(s, "failed", true); }, 10_000);
      }
    };
    return pc;
  }
  /** The three senders, each through the frame encryption (also while they carry no track). */
  function wire(s: Session, transceivers: RTCRtpTransceiver[]) {
    const [audio, camera, screen] = transceivers;
    for (const t of transceivers) t.direction = "sendrecv";
    preferVp8(camera);
    preferVp8(screen);
    attachSender(audio.sender, "audio", s);
    attachSender(camera.sender, "video", s);
    attachSender(screen.sender, "video", s);
    for (const t of transceivers) attachReceiver(t.receiver, s);
    s.senders = { audio: audio.sender, camera: camera.sender, screen: screen.sender };
  }
  async function addCandidates(s: Session) {
    if (!s.pc?.remoteDescription || !s.peer) return;
    const ready = s.candidates.filter((c) => c.from === s.peer);
    s.candidates = s.candidates.filter((c) => c.from !== s.peer);
    for (const c of ready) await s.pc.addIceCandidate(c.candidate).catch(() => {});
  }
  /** The caller's device writes "Voice call started" once the call connects. */
  async function recordStarted(s: Session) {
    if (s.role !== "caller" || s.startedRecorded) return;
    s.startedRecorded = true;
    s.startedLine = record(s, "started", 0);
    await s.startedLine;
  }
  /** A history line is an ordinary encrypted message: a send that fails (a sync racing it, a
   *  short network drop) is retried a few times so the line is not lost. */
  async function record(s: Session, outcome: string, seconds: number) {
    for (let attempt = 0; attempt < 4; attempt++) {
      try {
        await deps.core("call_record", { chat_id: s.view.chatId, call_id: s.view.id, media: s.view.media, outcome, seconds });
        records.push({ outcome, attempt, error: null });
        break;
      } catch (error) {
        records.push({ outcome, attempt, error: String(error) });
        await new Promise((r) => setTimeout(r, 800 * (attempt + 1)));
      }
    }
    await deps.refreshChat(s.view.chatId).catch(() => {});
  }
  function stopTracks(s: Session) {
    s.mic?.getTracks().forEach((t) => t.stop());
    s.camera?.stop();
    s.screen?.stop();
    s.camera = null;
    s.screen = null;
  }

  /** End the call on this device; `tell` sends hang up/decline to the other side first. */
  async function finish(s: Session, reason: CallEnd, tell: boolean) {
    if (s.view.phase === "ended") return;
    const wasActive = s.view.phase === "active";
    const seconds = s.view.startedAt ? Math.round((Date.now() - s.view.startedAt) / 1000) : 0;
    if (s.ringTimer) clearTimeout(s.ringTimer);
    if (s.disconnectTimer) clearTimeout(s.disconnectTimer);
    if (s.connectTimer) clearTimeout(s.connectTimer);
    if (s.adaptTimer) clearInterval(s.adaptTimer);
    update({ phase: "ended", ended: reason, camera: false, screen: false, streams: { local: null, camera: null, screen: null } });
    // What this browser transcribed goes to the chat once its last pieces are done.
    if (s.run) void postTranscript(s);
    endTone(reason);
    stopTracks(s);
    s.pc?.close();
    if (s.remote) s.remote.srcObject = null;
    frames().postMessage({ type: "forget" });
    handled.add(s.view.id);
    // "Call ended" shows briefly, then the screen closes by itself (owner, 12 Dec 2026: the timer
    // used to wait for the history line, so the screen stayed until Close). Calls that offer
    // something (a reason, "Leave a voice message") stay until closed.
    setTimeout(() => {
      if (session === s) session = null;
      if (calls.current?.id === s.view.id && calls.current.phase === "ended" && !keepsEndedScreen(calls.current)) calls.current = null;
      calls.minimized = false;
    }, ENDED_SCREEN_MS);
    const serverReason = reason === "completed" || reason === "declined" || reason === "missed" || reason === "cancelled" || reason === "busy" ? reason : "failed";
    if (tell && reason !== "answered_elsewhere") {
      const kind = s.view.direction === "incoming" && !wasActive && reason === "declined" ? "decline" : "hangup";
      // The other side learns that the network, not a person, ended the call.
      await send(s, NETWORK_ENDS.has(reason) && kind === "hangup" ? { kind, reason: "network" } : { kind }).catch(() => {});
      await setState(s.view.id, "ended", serverReason).catch(() => {});
    }
    // The caller's device writes the history line (an ordinary encrypted chat message).
    if (s.role === "caller" && !s.recorded && reason !== "unsupported" && reason !== "microphone" && reason !== "not_allowed"
      // Refused by the server before it rang (guest daily minutes): no call took place.
      && reason !== "guest_limit") {
      s.recorded = true;
      const outcome = wasActive ? "completed" : serverReason;
      // "Started" goes first, so the lines stay in order.
      await s.startedLine;
      await record(s, outcome, wasActive ? seconds : 0);
    }
  }

  // ---- incoming ------------------------------------------------------------------------------
  async function selfId() {
    return deps.self() ?? (await deps.core<{ account?: { id: string } | null }>("status").catch(() => null))?.account?.id ?? null;
  }
  async function onCalls(list: LiveCall[]) {
    const self = await selfId();
    const s = session;
    if (s && s.view.phase !== "ended") {
      const live = list.find((c) => c.id === s.view.id);
      if (s.role === "callee" && s.view.phase === "incoming") {
        if (!live) await finish(s, "missed", false);
        else if (live.state === "answered") await finish(s, "answered_elsewhere", false);
      } else if (!live && s.view.phase !== "calling") {
        // Ended on the other side (or by the server after the ring time).
        await finish(s, s.view.phase === "active" ? "completed" : s.role === "caller" ? "missed" : "cancelled", false);
      }
    }
    for (const c of list) {
      if (c.caller_id === self || handled.has(c.id) || c.state !== "ringing") continue;
      handled.add(c.id);
      const busy = (session && session.view.phase !== "ended") || group.active();
      const me = (await deps.core<{ participant: string }>("call_participant")).participant;
      const epochGuess = early.get(c.id)?.[0]?.epoch_id;
      if (busy) {
        if (epochGuess) {
          const fake = { view: { id: c.id, chatId: c.conversation_id } as CallView, epoch: epochGuess, me } as Session;
          await send(fake, { kind: "busy" }).catch(() => {});
        }
        await setState(c.id, "ended", "busy").catch(() => {});
        continue;
      }
      const v = view(c.id, c.conversation_id, "incoming", "incoming", c.media === "video" ? "video" : "audio");
      if (!v) continue;
      v.videoAllowed = c.video_allowed !== false;
      const next = newSession(v, "callee", { epoch: epochGuess ?? "", me, callerId: c.caller_id, recorded: false });
      show(next);
      startTone("ring");
      for (const sig of early.get(c.id) ?? []) await onSignal(sig);
      early.delete(c.id);
    }
  }

  async function onSignal(o: Opened) {
    const s = session;
    const self = await selfId();
    const sig = o.signal;
    if (!s || s.view.id !== o.call_id) {
      if (!handled.has(o.call_id)) early.set(o.call_id, [...(early.get(o.call_id) ?? []), o]);
      return;
    }
    if (sig.from === s.me || s.view.phase === "ended") return;
    if (!s.epoch) s.epoch = o.epoch_id;
    const fromOwnAccount = o.sender_id === self;
    // Call transcription: the other side asks, answers, pauses or stops (transcribe.ts).
    if (sig.kind === "transcribe") {
      if (fromOwnAccount || !s.peer || sig.from !== s.peer || !sig.state) return;
      if (sig.state === "cap") applyTranscribe(s, { type: "cap", by: sig.from, level: Number(sig.level ?? 0), power: Number(sig.power ?? 1) });
      else if (sig.section) applyTranscribe(s, { type: sig.state, by: sig.from, section: sig.section });
      return;
    }
    // The other side's microphone, camera and screen.
    if (sig.kind === "media" && !fromOwnAccount && (!s.peer || sig.from === s.peer)) {
      update({ remoteMuted: !!sig.muted, remoteCamera: !!sig.camera, remoteScreen: !!sig.screen });
      return;
    }
    if (s.role === "callee") {
      if (fromOwnAccount) {
        // Another of this account's devices took or declined the call.
        if (s.view.phase === "incoming" && (sig.kind === "accept" || sig.kind === "answer")) await finish(s, "answered_elsewhere", false);
        if (s.view.phase === "incoming" && sig.kind === "decline") await finish(s, "declined", false);
        return;
      }
      if (o.sender_id !== s.callerId) return;
      if (sig.kind === "offer") {
        s.offer = sig;
        s.peer = sig.from;
        if (s.view.phase === "incoming") await send(s, { kind: "ringing", to: sig.from }).catch(() => {});
      } else if (sig.kind === "candidate" && sig.candidate) {
        s.candidates.push({ from: sig.from, candidate: sig.candidate });
        await addCandidates(s);
      } else if (sig.kind === "hangup") {
        await finish(s, hangupEnd(s, sig), false);
      }
      return;
    }
    // Caller.
    if (fromOwnAccount) return;
    if (sig.to && sig.to !== s.me) return;
    switch (sig.kind) {
      case "ringing":
        if (s.view.phase === "calling") {
          update({ phase: "ringing" });
          startTone("ringback");
        }
        break;
      case "accept":
        if (!s.peer) s.peer = sig.from;
        if (s.view.phase === "calling" || s.view.phase === "ringing") {
          connecting(s);
        }
        break;
      case "answer":
        if (s.peer && s.peer !== sig.from) return;
        s.peer = sig.from;
        if (s.ringTimer) clearTimeout(s.ringTimer);
        if (s.view.phase !== "active") connecting(s);
        await keys(s);
        await s.pc?.setRemoteDescription({ type: "answer", sdp: sig.sdp });
        await addCandidates(s);
        break;
      case "candidate":
        if (sig.candidate) {
          s.candidates.push({ from: sig.from, candidate: sig.candidate });
          await addCandidates(s);
        }
        break;
      case "decline":
        await finish(s, "declined", false);
        await setState(s.view.id, "ended", "declined").catch(() => {});
        break;
      case "busy":
        await finish(s, "busy", false);
        break;
      case "hangup":
        await finish(s, hangupEnd(s, sig), false);
        break;
    }
  }

  // ---- call transcription (docs/specs/voice-transcription.md "D. Calls") ------------------------
  function applyTranscribe(s: Session, event: TranscribeEvent) {
    const before = s.view.transcribe ?? transcribeIdle([s.me, ...(s.peer ? [s.peer] : [])]);
    const step = transcribeStep(before, event, s.me);
    const next = step.state;
    update({ transcribe: next, canTranscribe: canRequest(next) });
    // Asked while minimised: the call screen comes back so the prompt can be answered.
    if (next.status === "asked" && before.status !== "asked") calls.minimized = false;
    // The elected device transcribes: start, hand over or stop this browser's part.
    void transcriptRun(s).update(next, step.ended);
  }
  /** This browser's transcript part: its microphone and the other side's audio, by account. */
  function transcriptRun(s: Session) {
    s.run ??= new CallTranscriptRun(s.me, () => [
      ...(s.mic ? [{ speaker: s.me.split(":")[0], stream: s.mic, muted: () => s.view.muted }] : []),
      ...(s.peer && s.remote?.srcObject instanceof MediaStream ? [{ speaker: s.peer.split(":")[0], stream: s.remote.srcObject }] : []),
    ], () => void failCap(s));
    return s.run;
  }
  /** Tells the other side what this browser can do, so both elect the same transcribing device. */
  async function announceCap(s: Session) {
    const cap = await browserCap();
    if (session !== s || s.view.phase !== "active") return;
    applyTranscribe(s, { type: "cap", by: s.me, ...cap });
    void send(s, { kind: "transcribe", state: "cap", level: cap.level, power: cap.power }).catch(() => {});
  }
  /** Transcribing failed here: level 0, so the next device takes over. */
  async function failCap(s: Session) {
    const power = s.view.transcribe?.caps[s.me]?.power ?? 1;
    applyTranscribe(s, { type: "cap", by: s.me, level: 0, power });
    void send(s, { kind: "transcribe", state: "cap", level: 0, power }).catch(() => {});
  }
  /** The call ended here: post the sections this browser transcribed (rough, end-to-end encrypted). */
  async function postTranscript(s: Session) {
    const sections = await s.run?.finish();
    if (!sections?.length || !sections.some((x) => x.lines.length)) return;
    for (let attempt = 0; attempt < 4; attempt++) {
      try {
        await deps.core("call_transcript_record", { chat_id: s.view.chatId, call_id: s.view.id, media: s.view.media, sections: wireSections(sections), rough: true });
        break;
      } catch {
        await new Promise((r) => setTimeout(r, 800 * (attempt + 1)));
      }
    }
    await deps.refreshChat(s.view.chatId).catch(() => {});
  }
  /** Turn it on (when some device in the call can transcribe), answer, or stop. */
  function transcribe(action: "toggle" | "allow" | "decline") {
    if (calls.current?.group) return group.transcribe(action);
    const s = session;
    const t = s?.view.transcribe;
    if (!s || !t || s.view.phase !== "active") return;
    const state = action === "toggle" ? toggleAction(t, false)
      : t.status === "asked" ? action : null;
    if (!state) return;
    const section = state === "request" ? newSectionId() : t.section;
    if (!section) return;
    const requester = state === "request" ? s.me : t.requester;
    void send(s, { kind: "transcribe", state, section, ...(requester ? { requester } : {}) }).catch(() => {});
    applyTranscribe(s, { type: state, by: s.me, section });
  }

  // ---- actions -------------------------------------------------------------------------------
  async function start(chatId: string, media: CallMedia) {
    if (isGroupChat(chatId)) return group.start(chatId, media);
    const draft = view(`pending-${Date.now()}`, chatId, "outgoing", "calling", media);
    if (!draft) return;
    const s = newSession(draft, "caller", { callerId: (await selfId()) ?? "" });
    show(s);
    // Ringback from the start (the other phone may still be waking up from its push).
    startTone("ringback");
    if (!support) return void finish(s, "unsupported", false);
    s.mic = await microphone();
    if (!s.mic) return void finish(s, "microphone", false);
    let started: Started;
    try {
      started = await deps.core<Started>("call_start", { chat_id: chatId, media });
    } catch (error) {
      const message = String((error as Error).message ?? error);
      return void finish(s, /not_met|not_connected|account_suspended/.test(message) ? "not_allowed" : message.includes("call_in_progress") ? "busy" : message.includes("guest_daily_call_limit") ? "guest_limit" : "failed", false);
    }
    if (session !== s) return;
    s.view.id = started.id;
    update({ id: started.id, videoAllowed: started.video_allowed !== false });
    s.epoch = started.epoch_id;
    s.me = started.participant;
    s.recorded = false;
    handled.add(started.id);
    const pc = connection(s, started.ice_servers, started.relay_required || calls.alwaysRelay);
    s.pc = pc;
    const mic = s.mic.getAudioTracks()[0];
    wire(s, [
      pc.addTransceiver(mic, { direction: "sendrecv" }),
      pc.addTransceiver("video", { direction: "sendrecv" }),
      pc.addTransceiver("video", { direction: "sendrecv" }),
    ]);
    // Our own key first, so the first frames already leave encrypted.
    const own = await deps.core<{ media: Record<string, string>; post_quantum?: boolean }>("call_keys", { chat_id: chatId, call_id: started.id, epoch_id: s.epoch, participants: [s.me] });
    const material = Uint8Array.from(atob(own.media[s.me]), (c) => c.charCodeAt(0)).buffer;
    frames().postMessage({ type: "key", participant: s.me, index: 0, material }, [material]);
    s.keysFor.add(s.me);
    if (session === s && s.view.postQuantum !== (own.post_quantum === true)) update({ postQuantum: own.post_quantum === true });
    if (media === "video" && s.view.videoAllowed) await setCamera(true);
    const offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    await send(s, { kind: "offer", sdp: pc.localDescription?.sdp, media });
    s.ringTimer = setTimeout(() => { if (session === s && (s.view.phase === "calling" || s.view.phase === "ringing")) void finish(s, "missed", true); }, (started.ring_seconds ?? 45) * 1000);
    schedule(0);
  }

  async function accept(video = true) {
    if (calls.current?.group) return group.accept(video);
    const s = session;
    if (!s || s.role !== "callee" || s.view.phase !== "incoming") return;
    stopTone();
    update({ phase: "connecting" });
    if (!support) return void finish(s, "unsupported", true);
    try {
      await setState(s.view.id, "answered");
    } catch (error) {
      return void finish(s, String(error).includes("guest_daily_call_limit") ? "guest_limit" : "answered_elsewhere", false);
    }
    s.mic = await microphone();
    if (!s.mic) return void finish(s, "microphone", true);
    const turn = await deps.core<{ ice_servers: IceServer[]; relay_required: boolean; video_allowed?: boolean }>("call_turn", { call_id: s.view.id }).catch(() => null);
    // The call service didn't answer with relay details: this device can't reach it.
    if (!turn) return void finish(s, "network_server", true);
    update({ videoAllowed: turn.video_allowed !== false && s.view.videoAllowed });
    // The offer may still be on its way.
    for (let i = 0; i < 40 && !s.offer && session === s; i++) {
      await poll();
      if (!s.offer) await new Promise((r) => setTimeout(r, 250));
    }
    // The caller's offer never arrived: its device can't be reached.
    if (!s.offer?.sdp || !s.peer) return void finish(s, "network_peer", true);
    const pc = connection(s, turn.ice_servers, turn.relay_required || calls.alwaysRelay);
    s.pc = pc;
    connecting(s);
    await keys(s);
    await send(s, { kind: "accept", to: s.peer });
    await pc.setRemoteDescription({ type: "offer", sdp: s.offer.sdp });
    wire(s, pc.getTransceivers().slice(0, 3));
    await s.senders.audio?.replaceTrack(s.mic.getAudioTracks()[0]);
    if (video && s.view.media === "video" && s.view.videoAllowed) await setCamera(true);
    await addCandidates(s);
    const answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    await send(s, { kind: "answer", to: s.peer, sdp: pc.localDescription?.sdp });
    s.answerSent = true;
    for (const candidate of s.outgoing.splice(0)) await send(s, { kind: "candidate", to: s.peer, candidate }).catch(() => {});
    schedule(0);
  }

  async function decline() {
    if (calls.current?.group) return group.decline();
    const s = session;
    if (!s || s.role !== "callee" || s.view.phase !== "incoming") return;
    await finish(s, "declined", true);
  }
  async function hangUp() {
    if (calls.current?.group) return group.hangUp();
    const s = session;
    if (!s) return;
    if (s.view.phase === "ended") {
      calls.current = null;
      return;
    }
    if (s.role === "callee" && s.view.phase === "incoming") return decline();
    await finish(s, s.view.phase === "active" ? "completed" : "cancelled", true);
  }
  /** "Leave a message": the unanswered call ends as cancelled; its microphone and camera live on. */
  async function leaveMessage(): Promise<MediaStream | null> {
    const s = session;
    if (!s || s.role !== "caller" || s.view.phase === "ended") return null;
    const tracks: MediaStreamTrack[] = [];
    for (const track of s.mic?.getAudioTracks() ?? []) {
      track.enabled = true;
      tracks.push(track);
    }
    if (s.camera) tracks.push(s.camera);
    s.mic = null;
    s.camera = null;
    await finish(s, "cancelled", true);
    const live = tracks.filter((track) => track.readyState === "live");
    return live.length ? new MediaStream(live) : null;
  }
  function setMuted(muted: boolean) {
    if (calls.current?.group) return group.setMuted(muted);
    const s = session;
    if (!s) return;
    s.mic?.getAudioTracks().forEach((t) => (t.enabled = !muted));
    sendMedia(s);
  }
  async function useCamera(s: Session, track: MediaStreamTrack) {
    const old = s.camera;
    s.camera = track;
    await s.senders.camera?.replaceTrack(track);
    old?.stop();
    await tune(s.senders.camera, "camera", s.level);
    const facing = (track.getSettings().facingMode as "user" | "environment" | undefined) ?? s.view.facing;
    const list = await cameras();
    update({ camera: true, facing, canSwitch: list.length > 1, streams: { ...s.view.streams, local: new MediaStream([track]) } });
  }
  async function setCamera(on: boolean) {
    if (calls.current?.group) return group.setCamera(on);
    const s = session;
    if (!s || s.view.phase === "ended" || !s.senders.camera) return;
    if (on) {
      if (!s.view.videoAllowed) return;
      const track = await cameraTrack(s.view.facing);
      if (!track) {
        deps.notify(t("calls.cameraNeeded"));
        return;
      }
      await useCamera(s, track);
    } else {
      await s.senders.camera.replaceTrack(null);
      s.camera?.stop();
      s.camera = null;
      update({ camera: false, streams: { ...s.view.streams, local: null } });
    }
    sendMedia(s);
  }
  async function switchCamera() {
    if (calls.current?.group) return group.switchCamera();
    const s = session;
    if (!s?.camera) return;
    const list = await cameras();
    const current = s.camera.getSettings().deviceId;
    const facing = s.view.facing === "user" ? "environment" : "user";
    // Phones: the other facing; computers with several cameras: the next one.
    const next = list.length > 2 ? list[(list.findIndex((d) => d.deviceId === current) + 1) % list.length]?.deviceId : undefined;
    const track = await cameraTrack(facing, next);
    if (!track) return;
    await useCamera(s, track);
    update({ facing: (track.getSettings().facingMode as "user" | "environment" | undefined) ?? facing });
  }
  async function setScreen(on: boolean) {
    const s = session;
    if (!s || s.view.phase !== "active" || !s.senders.screen) return;
    if (on) {
      if (!s.view.videoAllowed) return;
      let stream: MediaStream | null = null;
      const injected = TEST ? (window as unknown as { __socialhubTestScreen?: () => MediaStream }).__socialhubTestScreen : undefined;
      try {
        stream = injected ? injected() : await navigator.mediaDevices.getDisplayMedia({ video: { frameRate: { ideal: 15, max: 30 } }, audio: false });
      } catch {
        return;
      }
      const track = stream?.getVideoTracks()[0];
      if (!track) return;
      track.contentHint = "detail";
      track.onended = () => { if (session === s && s.screen === track) void setScreen(false); };
      s.screen = track;
      await s.senders.screen.replaceTrack(track);
      await tune(s.senders.screen, "screen", s.level);
      update({ screen: true });
    } else {
      await s.senders.screen.replaceTrack(null);
      s.screen?.stop();
      s.screen = null;
      update({ screen: false });
    }
    sendMedia(s);
  }
  return {
    start, accept, decline, hangUp, setMuted, setCamera, switchCamera, setScreen, transcribe, leaveMessage,
    join: (chatId: string, media: CallMedia) => group.join(chatId, media),
    wake: () => schedule(0),
    stop() {
      stopped = true;
      if (pollTimer) clearTimeout(pollTimer);
      document.removeEventListener("visibilitychange", onVisible);
      if (session) void finish(session, "completed", true);
      group.stop();
      worker?.terminate();
      worker = null;
    },
  };
}
