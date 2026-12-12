import { events, record as recordDiagnostic, recordRTC } from "#lib/diagnostics/log";
import { t } from "#lib/i18n";
/**
 * Group calls for accounts (docs/specs/calls.md "Group calls"): a peer-to-peer **mesh**. Every
 * device in the call has one WebRTC connection to every other device; the server only rings,
 * keeps the seats and relays sealed signals (no media server). Media stays end-to-end encrypted
 * exactly like one-to-one calls: each sender encrypts every frame with its own key derived from
 * the group's MLS epoch (`frame-worker.ts`), on top of DTLS-SRTP per connection.
 *
 * Seats (Marco, 6 Dec 2026; the server enforces them): up to 3 devices hold a video seat (they
 * send and receive video, so each sends at most two video streams), up to 6 devices in a call
 * (the others audio only). Video aims at 360p and drops further with the uplink, a CPU that
 * can't keep up, device pressure (thermal) or a low battery (`groupVideoLevel`).
 *
 * Who offers: for each pair, the device with the smaller participant id. A newcomer announces
 * itself with `join` (to everyone); each device already in the call answers with an `offer`
 * (when it is the smaller id) or `hello` (then the newcomer offers). Offers, answers and
 * candidates go to one account only (`to_account`), still sealed with the call's key.
 *
 * **SFU switch point** (docs/specs/calls.md "Server-routed mode"): the server says which
 * `transport` a call uses. Today it is always `mesh` and this module runs it; a later `sfu`
 * transport would get its own module with the same `GroupCalls` surface (start, join, leave,
 * camera, mute) and the same keys, picked in `engine.ts` by that field, with mesh kept as the
 * privacy preference.
 */
import { calls, keepsEndedScreen, ENDED_SCREEN_MS, type CallEnd, type CallMedia, type CallParticipant, type CallView, GROUP_SEATS } from "./state";
import { connectTone, endTone, startTone, stopTone } from "./ringtone";
import { GROUP_CAPTURE, GROUP_VIDEO_LEVELS, groupVideoLevel } from "./group-levels";
import { selectedIcePair } from "./ice-stats";
import { canRequest, newSectionId, toggleAction, transcribeIdle, transcribeStep, transcriberOf, type TranscribeCap, type TranscribeEvent } from "./transcribe";
import { browserCap, CallTranscriptRun, wireSections } from "./call-transcriber";
export { GROUP_CAPTURE, GROUP_VIDEO_LEVELS, groupVideoLevel };

type Core = <T = unknown>(op: string, args?: object) => Promise<T>;
interface IceServer { urls: string | string[]; username?: string; credential?: string }
export interface GroupParticipantRecord { account_id: string; participant: string; video: boolean }
/** A group call as the server shows it to a member (`POST /calls`, `/join`, the poll's list). */
export interface GroupCallRecord {
  id: string; kind: "group"; conversation_id: string; caller_id: string; media: string; epoch_id: string;
  state: "ringing" | "running" | "ended"; joined: boolean; participants: GroupParticipantRecord[]; direct: string[];
  video_seats: number; max_participants: number; transport: string; ring_seconds: number; created_at: string;
  answered_at?: string | null; ice_servers?: IceServer[]; participant?: string; post_quantum?: boolean;
}
interface Opened { seq: number; call_id: string; conversation_id: string; epoch_id: string; sender_id: string; signal: Signal }
interface Signal {
  kind: string; from: string; to?: string; sdp?: string; candidate?: RTCIceCandidateInit; muted?: boolean; camera?: boolean; media?: string;
  /** `transcribe` (transcribe.ts): its state, section and requester; `cap` carries level and power. */
  state?: "request" | "allow" | "decline" | "active" | "paused" | "stop" | "cap"; section?: string; requester?: string; level?: number; power?: number;
}

export interface GroupDeps {
  core: Core;
  /** The group's title (null when this isn't a group chat this device knows). */
  group(chatId: string): { title: string } | null;
  /** An account's app person id and name (the device's own data). */
  member(accountId: string): { personId: string; name: string };
  self(): Promise<string | null>;
  refreshChat(chatId: string): Promise<void>;
  notify(text: string): void;
  /** The frame encryption worker shared with one-to-one calls. */
  frames(): Worker;
  /** Encoded transforms available ("script" or "streams"); null: no end-to-end encrypted calls. */
  support: "script" | "streams" | null;
  /** A one-to-one call is running (a group call doesn't ring over it). */
  busy(): boolean;
  /** Poll the server now. */
  wake(): void;
}

interface Peer {
  id: string;
  account: string;
  pc: RTCPeerConnection;
  /** This device created the offer (it has the smaller participant id). */
  offerer: boolean;
  createdAt: number;
  senders: { audio: RTCRtpSender | null; camera: RTCRtpSender | null };
  /** Candidates that arrived before the remote description. */
  pending: RTCIceCandidateInit[];
  state: CallParticipant["state"];
  video: boolean;
  camera: boolean;
  muted: boolean;
  speaking: boolean;
  stream: MediaStream | null;
  audio: HTMLAudioElement | null;
  relayed: boolean | null;
  level: number;
  cpuStrikes: number;
  disconnectTimer?: ReturnType<typeof setTimeout>;
}
interface Session {
  view: CallView;
  chatId: string;
  id: string;
  epoch: string;
  me: string;
  account: string;
  starter: boolean;
  /** This device holds a video seat. */
  seat: boolean;
  peers: Map<string, Peer>;
  offering: Set<string>;
  /** The server's list (participant id → record), from the last check-in. */
  listed: Map<string, GroupParticipantRecord & { since: number }>;
  /** Candidates from devices before their offer arrived. */
  early: Map<string, RTCIceCandidateInit[]>;
  mic: MediaStream | null;
  camera: MediaStreamTrack | null;
  ice: IceServer[];
  direct: Set<string>;
  cert: RTCCertificate | null;
  keys: Set<string>;
  joinedAt: number;
  aloneSince: number | null;
  hadOthers: boolean;
  startedRecorded: boolean;
  startedLine?: Promise<void>;
  heartbeat?: ReturnType<typeof setInterval>;
  monitor?: ReturnType<typeof setInterval>;
  ringTimer?: ReturnType<typeof setTimeout>;
  codeFor: string;
  /** This device's part of the call's transcript, and what it said it can do (transcribe.ts). */
  run?: CallTranscriptRun;
  cap?: TranscribeCap;
}

const HEARTBEAT_MS = 10_000;
/** A listed device we have no connection with after this long gets an offer or a hello again. */
const RECONNECT_MS = 8_000;
/** Alone in the call after everyone else left: leave after this long. */
const ALONE_MS = 3 * 60_000;

export function createGroupCalls(deps: GroupDeps) {
  let session: Session | null = null;
  /** "Join with camera off" in a video call still takes a video seat (to see the others). */
  let wantCamera = true;
  /** Group calls this device has shown or dismissed (the incoming sheet shows once). */
  const handled = new Set<string>();
  const receiving = new WeakSet<RTCRtpReceiver>();
  /** Device pressure (Compute Pressure API where the browser has it) and the battery. */
  let pressure = "nominal";
  let batteryLow = false;
  let observer: { observe(source: string): Promise<void>; disconnect(): void } | null = null;

  async function watchDevice() {
    const Pressure = (globalThis as unknown as { PressureObserver?: new (cb: (records: { state: string }[]) => void) => typeof observer }).PressureObserver;
    if (Pressure && !observer) {
      try {
        observer = new Pressure((records) => { pressure = records[records.length - 1]?.state ?? pressure; });
        await observer!.observe("cpu");
      } catch {
        observer = null;
      }
    }
    const battery = await (navigator as unknown as { getBattery?: () => Promise<{ level: number; charging: boolean; onlevelchange: unknown; onchargingchange: unknown }> }).getBattery?.().catch(() => null);
    if (battery) {
      const check = () => { batteryLow = battery.level < 0.2 && !battery.charging; };
      check();
      battery.onlevelchange = check;
      battery.onchargingchange = check;
    }
  }

  // ---- view ------------------------------------------------------------------------------------
  function newView(id: string, chatId: string, direction: CallView["direction"], phase: CallView["phase"], media: CallMedia, starter: string): CallView | null {
    const group = deps.group(chatId);
    if (!group) return null;
    const who = deps.member(starter);
    return {
      id, chatId, personId: who.personId, title: group.title, direction, media, phase, startedAt: null, muted: false, relayed: null, code: null,
      ended: null, camera: false, facing: "user", canSwitch: false, screen: false, remoteCamera: false, remoteScreen: false, remoteMuted: false,
      videoAllowed: true, streams: { local: null, camera: null, screen: null }, postQuantum: false,
      group: { participants: [], videoSeats: GROUP_SEATS.video, maxParticipants: GROUP_SEATS.total, starterId: who.personId, starterName: who.name, videoFull: false, transport: "mesh" },
    };
  }
  function show(view: CallView) {
    calls.current = view;
    calls.minimized = false;
  }
  function update(s: Session, change: Partial<CallView>) {
    Object.assign(s.view, change);
    if (calls.current?.id === s.view.id) Object.assign(calls.current, change);
  }
  /** The participants as the tiles show them: this device first, then the server's order. */
  function render(s: Session) {
    const self: CallParticipant = {
      id: s.me, personId: "me", name: "You", self: true, video: s.seat, camera: !!s.camera, muted: s.view.muted,
      state: "connected", stream: s.camera ? new MediaStream([s.camera]) : null,
    };
    const others: CallParticipant[] = [];
    for (const [id, listed] of s.listed) {
      if (id === s.me) continue;
      const peer = s.peers.get(id);
      const who = deps.member(listed.account_id);
      others.push({
        id, personId: who.personId, name: who.name, video: listed.video, camera: !!peer?.camera && !!peer.stream && s.seat,
        muted: !!peer?.muted, state: peer?.state ?? "connecting", speaking: peer?.speaking, stream: s.seat ? peer?.stream ?? null : null,
      });
    }
    const relayed = [...s.peers.values()].some((p) => p.relayed);
    update(s, {
      group: { ...s.view.group!, participants: [self, ...others] },
      remoteCamera: others.some((p) => p.camera),
      relayed: s.peers.size ? relayed : null,
    });
    syncTranscribe(s);
  }

  // ---- call transcription (docs/specs/voice-transcription.md "D. Calls") ------------------------
  /** Everyone listed is a participant: who comes must allow, who goes is dropped (and handed over). */
  function syncTranscribe(s: Session) {
    if (s.view.phase !== "active" || !s.me) return;
    const t = s.view.transcribe ?? transcribeIdle([s.me]);
    if (!s.view.transcribe) update(s, { transcribe: t });
    const now = new Set([s.me, ...s.listed.keys()]);
    const came = [...now].filter((p) => !t.participants.includes(p));
    for (const p of t.participants.filter((p) => !now.has(p))) applyTranscribe(s, { type: "leave", participant: p });
    for (const p of came) applyTranscribe(s, { type: "join", participant: p });
    if (came.some((p) => p !== s.me)) {
      // Newcomers learn what this device can do, and (from the transcribing device) that a run is on.
      if (s.cap) void send(s, { kind: "transcribe", state: "cap", level: s.cap.level, power: s.cap.power }).catch(() => {});
      const after = s.view.transcribe!;
      if (after.section && transcriberOf(after) === s.me) {
        void send(s, { kind: "transcribe", state: after.status === "active" ? "active" : "paused", section: after.section, ...(after.requester ? { requester: after.requester } : {}) }).catch(() => {});
      }
    }
  }
  function applyTranscribe(s: Session, event: TranscribeEvent) {
    const before = s.view.transcribe ?? transcribeIdle([s.me]);
    const step = transcribeStep(before, event, s.me);
    update(s, { transcribe: step.state, canTranscribe: canRequest(step.state) });
    if (step.state.status === "asked" && before.status !== "asked") calls.minimized = false;
    void transcriptRun(s).update(step.state, step.ended);
  }
  /** This browser hears its microphone and every participant's own audio stream (one per person). */
  function transcriptRun(s: Session) {
    s.run ??= new CallTranscriptRun(s.me, () => [
      ...(s.mic ? [{ speaker: s.account, stream: s.mic, muted: () => s.view.muted }] : []),
      ...[...s.peers.values()].flatMap((p) => p.audio?.srcObject instanceof MediaStream ? [{ speaker: p.account, stream: p.audio.srcObject }] : []),
    ], () => {
      // Transcribing failed here: level 0, so the next device takes over.
      const power = s.cap?.power ?? 1;
      s.cap = { level: 0, power };
      applyTranscribe(s, { type: "cap", by: s.me, level: 0, power });
      void send(s, { kind: "transcribe", state: "cap", level: 0, power }).catch(() => {});
    });
    return s.run;
  }
  async function announceCap(s: Session) {
    const cap = await browserCap();
    if (session !== s || s.view.phase !== "active") return;
    s.cap = cap;
    applyTranscribe(s, { type: "cap", by: s.me, ...cap });
    void send(s, { kind: "transcribe", state: "cap", level: cap.level, power: cap.power }).catch(() => {});
  }
  /** Leaving: post the sections this browser transcribed (rough, end-to-end encrypted). */
  async function postTranscript(s: Session) {
    const sections = await s.run?.finish();
    if (!sections?.length || !sections.some((x) => x.lines.length)) return;
    for (let attempt = 0; attempt < 4; attempt++) {
      try {
        await deps.core("call_transcript_record", { chat_id: s.chatId, call_id: s.id, media: s.view.media, sections: wireSections(sections), rough: true });
        break;
      } catch {
        await new Promise((r) => setTimeout(r, 800 * (attempt + 1)));
      }
    }
    await deps.refreshChat(s.chatId).catch(() => {});
  }
  function transcribe(action: "toggle" | "allow" | "decline") {
    const s = session;
    const t = s?.view.transcribe;
    if (!s || !t || s.view.phase !== "active") return;
    const state = action === "toggle" ? toggleAction(t, false) : t.status === "asked" ? action : null;
    if (!state) return;
    const section = state === "request" ? newSectionId() : t.section;
    if (!section) return;
    const requester = state === "request" ? s.me : t.requester;
    void send(s, { kind: "transcribe", state, section, ...(requester ? { requester } : {}) }).catch(() => {});
    applyTranscribe(s, { type: state, by: s.me, section });
  }

  // ---- signals ---------------------------------------------------------------------------------
  const send = (s: Session, signal: Omit<Signal, "from">, toAccount?: string) =>
    deps.core("call_signal", { chat_id: s.chatId, call_id: s.id, epoch_id: s.epoch, signal: { ...signal, from: s.me }, ...(toAccount ? { to_account: toAccount } : {}) });

  async function key(s: Session, participant: string) {
    if (s.keys.has(participant)) return;
    const r = await deps.core<{ media: Record<string, string>; post_quantum?: boolean }>("call_keys", {
      chat_id: s.chatId, call_id: s.id, epoch_id: s.epoch, participants: [participant],
    });
    const material = Uint8Array.from(atob(r.media[participant]), (c) => c.charCodeAt(0)).buffer;
    deps.frames().postMessage({ type: "key", participant, index: 0, material }, [material]);
    s.keys.add(participant);
    if (s.view.postQuantum !== (r.post_quantum === true)) update(s, { postQuantum: r.post_quantum === true });
  }
  function attachSender(sender: RTCRtpSender, kind: "audio" | "video", s: Session) {
    const options = { direction: "send", participant: s.me, kind };
    if (deps.support === "script") sender.transform = new RTCRtpScriptTransform(deps.frames(), options);
    else {
      const { readable, writable } = (sender as unknown as { createEncodedStreams(): { readable: ReadableStream; writable: WritableStream } }).createEncodedStreams();
      deps.frames().postMessage({ type: "stream", ...options, readable, writable }, [readable as unknown as Transferable, writable as unknown as Transferable]);
    }
  }
  /** Each receiver decrypts with the key of the one device on the other end of its connection. */
  function attachReceiver(receiver: RTCRtpReceiver, participant: string) {
    if (receiving.has(receiver)) return;
    receiving.add(receiver);
    const options = { direction: "receive", participant, kind: receiver.track.kind };
    if (deps.support === "script") receiver.transform = new RTCRtpScriptTransform(deps.frames(), options);
    else {
      const { readable, writable } = (receiver as unknown as { createEncodedStreams(): { readable: ReadableStream; writable: WritableStream } }).createEncodedStreams();
      deps.frames().postMessage({ type: "stream", ...options, readable, writable }, [readable as unknown as Transferable, writable as unknown as Transferable]);
    }
  }
  function preferVp8(transceiver: RTCRtpTransceiver) {
    const codecs = RTCRtpReceiver.getCapabilities?.("video")?.codecs ?? [];
    const vp8 = codecs.filter((c) => /video\/(vp8|rtx)$/i.test(c.mimeType));
    if (vp8.some((c) => /vp8/i.test(c.mimeType))) {
      try {
        transceiver.setCodecPreferences(vp8);
      } catch {
        /* VP8 is the default anyway. */
      }
    }
  }
  /** Video goes to a device only while both hold a video seat and this camera is on. */
  async function applyVideo(s: Session, peer: Peer) {
    const track = s.camera && s.seat && peer.video ? s.camera : null;
    if (!peer.senders.camera || peer.senders.camera.track === track) return;
    await peer.senders.camera.replaceTrack(track).catch(() => {});
    if (track) await tune(peer, peer.level, true);
  }
  async function tune(peer: Peer, level: number, force = false) {
    const sender = peer.senders.camera;
    if (!sender?.track || (!force && level === peer.level)) return;
    peer.level = level;
    const params = sender.getParameters();
    if (!params.encodings?.length) params.encodings = [{}];
    Object.assign(params.encodings[0], GROUP_VIDEO_LEVELS[level]);
    (params as RTCRtpSendParameters & { degradationPreference?: string }).degradationPreference = "balanced";
    await sender.setParameters(params).catch(() => {});
  }

  function shouldOffer(peer: Peer | undefined) {
    // Join and hello can arrive back-to-back. Keep the outstanding offer alive long
    // enough for its answer; replace a stalled offer even if ICE never started.
    return !peer || (!peer.pc.remoteDescription && Date.now() - peer.createdAt > RECONNECT_MS);
  }
  function connection(s: Session, peer: { id: string; account: string }): Peer {
    const relay = calls.alwaysRelay || !s.direct.has(peer.account);
    const config: RTCConfiguration & { encodedInsertableStreams?: boolean } = {
      iceServers: s.ice,
      // Only relay candidates leave this device for people you haven't met in person.
      iceTransportPolicy: relay ? "relay" : "all",
      bundlePolicy: "max-bundle",
      ...(s.cert ? { certificates: [s.cert] } : {}),
    };
    if (deps.support === "streams") config.encodedInsertableStreams = true;
    const pc = new RTCPeerConnection(config);
    const listed = s.listed.get(peer.id);
    const p: Peer = {
      id: peer.id, account: peer.account, pc, offerer: s.me < peer.id, createdAt: Date.now(), senders: { audio: null, camera: null }, pending: [], state: "connecting",
      video: !!listed?.video, camera: false, muted: false, speaking: false, stream: null, audio: null, relayed: null, level: 0, cpuStrikes: 0,
    };
    pc.onicecandidate = (event) => {
      if (!event.candidate || session !== s || s.peers.get(p.id) !== p) return;
      void send(s, { kind: "candidate", to: p.id, candidate: event.candidate.toJSON() }, p.account).catch(() => {});
    };
    pc.ontrack = (event) => {
      attachReceiver(event.receiver, p.id);
      if (event.track.kind === "audio") {
        const el = p.audio ?? new Audio();
        el.autoplay = true;
        el.srcObject = new MediaStream([event.track]);
        p.audio = el;
        void el.play().catch(() => {});
        // Transcribing here: this person's stream is heard too.
        s.run?.source({ speaker: p.account, stream: el.srcObject });
      } else {
        p.stream = new MediaStream([event.track]);
        render(s);
      }
    };
    pc.onsignalingstatechange = () => recordDiagnostic(events.call, 2, ["stable", "have-local-offer", "have-remote-offer", "have-local-pranswer", "have-remote-pranswer", "closed"].indexOf(pc.signalingState) + 1);
    pc.oniceconnectionstatechange = () => recordDiagnostic(events.call, 3, ["new", "checking", "connected", "completed", "disconnected", "failed", "closed"].indexOf(pc.iceConnectionState) + 1);
    pc.onconnectionstatechange = () => {
      recordDiagnostic(events.call, 4, ["new", "connecting", "connected", "disconnected", "failed", "closed"].indexOf(pc.connectionState) + 1);
      if (session !== s || s.peers.get(p.id) !== p) return;
      const state = pc.connectionState;
      if (state === "connected") {
        if (p.disconnectTimer) clearTimeout(p.disconnectTimer);
        p.state = "connected";
        s.hadOthers = true;
        s.aloneSince = null;
        if (s.view.phase !== "active") {
          connectTone();
          if (s.ringTimer) clearTimeout(s.ringTimer);
          update(s, { phase: "active", startedAt: Date.now(), me: s.me, transcribe: transcribeIdle([s.me]) });
          void recordStarted(s);
          void announceCap(s);
        }
        void sendMedia(s, p);
        void securityCode(s);
        void relayed(s, p);
      } else if (state === "disconnected") {
        p.state = "reconnecting";
        if (p.disconnectTimer) clearTimeout(p.disconnectTimer);
        p.disconnectTimer = setTimeout(() => { if (pc.connectionState !== "connected") restartPeer(s, p); }, 8_000);
      } else if (state === "failed") {
        restartPeer(s, p);
      }
      render(s);
    };
    s.peers.set(p.id, p);
    return p;
  }
  function wire(s: Session, p: Peer, transceivers: RTCRtpTransceiver[]) {
    const [audio, camera] = transceivers;
    audio.direction = "sendrecv";
    camera.direction = "sendrecv";
    preferVp8(camera);
    attachSender(audio.sender, "audio", s);
    attachSender(camera.sender, "video", s);
    attachReceiver(audio.receiver, p.id);
    attachReceiver(camera.receiver, p.id);
    p.senders = { audio: audio.sender, camera: camera.sender };
  }
  /** Offer to a device (this device has the smaller id). */
  async function offerTo(s: Session, participant: string, account: string) {
    if (s.offering.has(participant) || !shouldOffer(s.peers.get(participant))) return;
    s.offering.add(participant);
    try {
      await key(s, participant);
      if (session !== s || s.view.phase === "ended" || !shouldOffer(s.peers.get(participant))) return;
      closePeer(s, participant);
      const p = connection(s, { id: participant, account });
      const mic = s.mic?.getAudioTracks()[0] ?? null;
      wire(s, p, [p.pc.addTransceiver(mic ?? "audio", { direction: "sendrecv" }), p.pc.addTransceiver("video", { direction: "sendrecv" })]);
      await applyVideo(s, p);
      await p.pc.setLocalDescription(await p.pc.createOffer());
      if (s.peers.get(participant) === p) {
        await send(s, { kind: "offer", to: participant, sdp: p.pc.localDescription?.sdp }, account);
      }
    } finally {
      s.offering.delete(participant);
    }
  }
  async function answerOffer(s: Session, from: string, account: string, sdp: string) {
    const existing = s.peers.get(from);
    // Both offered at once (shouldn't happen with the id rule): the smaller id's offer wins.
    if (existing?.offerer && !existing.pc.remoteDescription && s.me < from) return;
    closePeer(s, from);
    await key(s, from);
    const p = connection(s, { id: from, account });
    p.offerer = false;
    await p.pc.setRemoteDescription({ type: "offer", sdp });
    wire(s, p, p.pc.getTransceivers().slice(0, 2));
    const mic = s.mic?.getAudioTracks()[0];
    if (mic) await p.senders.audio?.replaceTrack(mic);
    await applyVideo(s, p);
    await addPending(s, p);
    await p.pc.setLocalDescription(await p.pc.createAnswer());
    await send(s, { kind: "answer", to: from, sdp: p.pc.localDescription?.sdp }, account);
  }
  async function addPending(s: Session, p: Peer) {
    if (!p.pc.remoteDescription) return;
    const queued = [...(s.early.get(p.id) ?? []), ...p.pending];
    s.early.delete(p.id);
    p.pending = [];
    for (const c of queued) await p.pc.addIceCandidate(c).catch(() => {});
  }
  function closePeer(s: Session, id: string) {
    const p = s.peers.get(id);
    if (!p) return;
    if (p.disconnectTimer) clearTimeout(p.disconnectTimer);
    s.run?.source({ speaker: p.account, stream: null });
    p.pc.close();
    if (p.audio) p.audio.srcObject = null;
    p.stream?.getTracks().forEach((t) => t.stop());
    s.peers.delete(id);
  }
  /** A connection that failed: the offerer starts it again (fresh relay credentials). */
  function restartPeer(s: Session, p: Peer) {
    if (session !== s || s.peers.get(p.id) !== p) return;
    closePeer(s, p.id);
    render(s);
    if (!s.listed.has(p.id)) return;
    if (s.me < p.id) void offerTo(s, p.id, p.account).catch(() => {});
    else void send(s, { kind: "hello", to: p.id }, p.account).catch(() => {});
  }
  function sendMedia(s: Session, p?: Peer) {
    const signal = { kind: "media", muted: s.view.muted, camera: !!s.camera && s.seat };
    if (p) return send(s, { ...signal, to: p.id }, p.account).catch(() => {});
    return send(s, signal).catch(() => {});
  }
  async function securityCode(s: Session) {
    const own = s.cert?.getFingerprints?.()[0]?.value;
    const prints = [...s.peers.values()]
      .filter((p) => p.state === "connected")
      .map((p) => p.pc.remoteDescription?.sdp?.match(/^a=fingerprint:\S+ ([0-9A-Fa-f:]+)\s*$/m)?.[1]?.toUpperCase())
      .filter((f): f is string => !!f);
    if (!own || !prints.length) return;
    const all = [own.toUpperCase(), ...prints].sort();
    const label = all.join(",");
    if (label === s.codeFor) return;
    s.codeFor = label;
    const r = await deps.core<{ code: { emoji: string[]; names: string[] }; post_quantum?: boolean }>("call_keys", {
      chat_id: s.chatId, call_id: s.id, epoch_id: s.epoch, participants: [], fingerprints: all,
    }).catch(() => null);
    if (r && session === s && s.codeFor === label) update(s, { code: r.code, postQuantum: r.post_quantum === true });
  }
  async function relayed(s: Session, p: Peer) {
    const report = await p.pc.getStats().catch(() => null);
    if (!report || session !== s || s.peers.get(p.id) !== p) return;
    const { type } = selectedIcePair(report);
    if (type) p.relayed = type === "relay";
    render(s);
  }
  /** Every 2 s: who is speaking; every 4 s: the video level per connection. */
  function startMonitor(s: Session) {
    let tick = 0;
    s.monitor = setInterval(async () => {
      if (session !== s) return;
      tick++;
      let changed = false;
      const streams = [...s.peers.values()].filter((p) => p.senders.camera?.track).length;
      for (const p of s.peers.values()) {
        const report = await p.pc.getStats().catch(() => null);
        if (!report) continue;
        let level = 0;
        let available: number | undefined;
        let cpu = false;
        report.forEach((e) => {
          if (e.type === "inbound-rtp" && e.kind === "audio" && typeof e.audioLevel === "number") level = e.audioLevel;
          if (e.type === "candidate-pair" && e.nominated && e.availableOutgoingBitrate) available = e.availableOutgoingBitrate;
          if (e.type === "outbound-rtp" && e.kind === "video" && e.qualityLimitationReason === "cpu") cpu = true;
        });
        const { pair, type } = selectedIcePair(report);
        if (pair && tick % 2 === 0) recordRTC(pair, type);
        const speaking = level > 0.04;
        if (speaking !== p.speaking) {
          p.speaking = speaking;
          changed = true;
        }
        // Connection state can arrive before ICE statistics have their selected pair.
        if (p.state === "connected") {
          if (type && p.relayed !== (type === "relay")) {
            p.relayed = type === "relay";
            changed = true;
          }
        }
        if (tick % 2 === 0 && p.senders.camera?.track) {
          p.cpuStrikes = cpu ? p.cpuStrikes + 1 : 0;
          await tune(p, groupVideoLevel({ available, streams, cpuLimited: p.cpuStrikes >= 2, pressure, batteryLow }));
        }
      }
      if (changed) render(s);
    }, 2000);
  }

  // ---- seats and check-ins -----------------------------------------------------------------------
  function list(s: Session, record: GroupCallRecord) {
    const now = Date.now();
    const next = new Map<string, GroupParticipantRecord & { since: number }>();
    for (const p of record.participants) next.set(p.participant, { ...p, since: s.listed.get(p.participant)?.since ?? now });
    s.listed = next;
    s.direct = new Set(record.direct ?? []);
    if (record.video_seats) s.view.group!.videoSeats = record.video_seats;
    if (record.max_participants) s.view.group!.maxParticipants = record.max_participants;
  }
  /** The server's answer to a check-in: drop devices that left (or were removed), follow video
   *  seats, and reach devices we still have no connection with. */
  async function reconcile(s: Session, record: GroupCallRecord) {
    list(s, record);
    if (!s.listed.has(s.me)) {
      // The account's seat moved to another of its devices.
      return void finish(s, "answered_elsewhere", false);
    }
    s.seat = !!s.listed.get(s.me)?.video;
    for (const id of [...s.peers.keys()]) if (!s.listed.has(id)) closePeer(s, id);
    for (const [id, listed] of s.listed) {
      if (id === s.me) continue;
      const peer = s.peers.get(id);
      if (peer) {
        if (peer.video !== listed.video) {
          peer.video = listed.video;
          await applyVideo(s, peer);
        }
      }
      if (Date.now() - Math.max(listed.since, s.joinedAt) > RECONNECT_MS && (s.me < id ? shouldOffer(peer) : !peer)) {
        listed.since = Date.now();
        if (s.me < id) void offerTo(s, id, listed.account_id).catch(() => {});
        else void send(s, { kind: "hello", to: id }, listed.account_id).catch(() => {});
      }
    }
    const others = [...s.listed.keys()].filter((id) => id !== s.me).length;
    if (!others && s.hadOthers) s.aloneSince ??= Date.now();
    if (others) s.aloneSince = null;
    render(s);
    if (s.aloneSince && Date.now() - s.aloneSince > ALONE_MS) void finish(s, "completed", true);
  }
  async function checkIn(s: Session) {
    try {
      const record = await deps.core<GroupCallRecord>("call_join", { call_id: s.id, participant: s.me, media: s.seat ? "video" : "audio" });
      if (session === s) await reconcile(s, record);
    } catch (error) {
      if (session === s && /call_ended|410/.test(String(error))) void finish(s, "completed", false);
    }
  }

  // ---- history lines -------------------------------------------------------------------------------
  async function record(s: Session, outcome: string, seconds: number) {
    for (let attempt = 0; attempt < 4; attempt++) {
      try {
        await deps.core("call_record", { chat_id: s.chatId, call_id: s.id, media: s.view.media, outcome, seconds });
        break;
      } catch {
        await new Promise((r) => setTimeout(r, 800 * (attempt + 1)));
      }
    }
    await deps.refreshChat(s.chatId).catch(() => {});
  }
  /** The starter's device writes "Group voice call started" once someone is connected. */
  async function recordStarted(s: Session) {
    if (!s.starter || s.startedRecorded) return;
    s.startedRecorded = true;
    s.startedLine = record(s, "started", 0);
    await s.startedLine;
  }

  // ---- lifecycle ---------------------------------------------------------------------------------
  async function prepare(s: Session, record: GroupCallRecord) {
    s.epoch = record.epoch_id;
    s.ice = record.ice_servers ?? [];
    s.joinedAt = Date.now();
    list(s, record);
    s.seat = !!s.listed.get(s.me)?.video;
    update(s, { postQuantum: record.post_quantum === true });
    try {
      s.cert = await RTCPeerConnection.generateCertificate({ name: "ECDSA", namedCurve: "P-256" } as EcKeyGenParams);
    } catch {
      s.cert = null;
    }
    await key(s, s.me);
    s.heartbeat = setInterval(() => void checkIn(s), HEARTBEAT_MS);
    startMonitor(s);
    void watchDevice();
    render(s);
  }
  async function microphone() {
    try {
      return await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true }, video: false });
    } catch {
      return null;
    }
  }
  async function cameraTrack(facing: "user" | "environment") {
    try {
      const stream = await navigator.mediaDevices.getUserMedia({
        audio: false,
        video: { facingMode: { ideal: facing }, width: { ideal: GROUP_CAPTURE.width }, height: { ideal: GROUP_CAPTURE.height }, frameRate: { ideal: GROUP_CAPTURE.frameRate } },
      });
      const track = stream.getVideoTracks()[0] ?? null;
      if (track) track.contentHint = "motion";
      return track;
    } catch {
      return null;
    }
  }
  function newSession(view: CallView, chatId: string, account: string, starter: boolean): Session {
    return {
      view, chatId, id: view.id, epoch: "", me: "", account, starter, seat: false, peers: new Map(), offering: new Set(), listed: new Map(), early: new Map(),
      mic: null, camera: null, ice: [], direct: new Set(), cert: null, keys: new Set(), joinedAt: Date.now(), aloneSince: null,
      hadOthers: false, startedRecorded: false, codeFor: "",
    };
  }

  async function finish(s: Session, reason: CallEnd, leave: boolean) {
    if (s.view.phase === "ended") return;
    if (s.heartbeat) clearInterval(s.heartbeat);
    if (s.monitor) clearInterval(s.monitor);
    if (s.ringTimer) clearTimeout(s.ringTimer);
    const wasActive = s.view.phase === "active";
    update(s, { phase: "ended", ended: reason, camera: false, streams: { local: null, camera: null, screen: null } });
    if (s.run) void postTranscript(s);
    endTone(reason);
    for (const id of [...s.peers.keys()]) closePeer(s, id);
    s.mic?.getTracks().forEach((t) => t.stop());
    s.camera?.stop();
    s.camera = null;
    deps.frames().postMessage({ type: "forget" });
    handled.add(s.id);
    // "Call ended" briefly, then closed, without waiting for the leave and the history line.
    setTimeout(() => {
      if (session === s) session = null;
      if (calls.current?.id === s.id && calls.current.phase === "ended" && !keepsEndedScreen(calls.current)) calls.current = null;
      calls.minimized = false;
    }, wasActive || reason !== "completed" ? ENDED_SCREEN_MS : 0);
    if (leave && s.me) {
      await send(s, { kind: "leave" }).catch(() => {});
      const left = await deps.core<{ ended: boolean; answered: boolean; seconds: number }>("call_leave", { call_id: s.id }).catch(() => null);
      // The last one out writes how the call went (the starter's device wrote "started").
      if (left?.ended) {
        await s.startedLine;
        await record(s, left.answered ? "completed" : "missed", left.answered ? left.seconds : 0);
      }
    }
    delete calls.running[s.chatId];
    deps.wake();
  }

  /** A join refused for its seats: `call_full` ends; `video_full` offers audio only. */
  function refused(view: CallView, error: unknown): boolean {
    const text = String((error as Error)?.message ?? error);
    if (text.includes("video_full")) {
      view.phase = "incoming";
      view.group!.videoFull = true;
      show(view);
      return true;
    }
    if (text.includes("call_full") || text.includes("call_ended") || text.includes("410")) {
      view.phase = "ended";
      view.ended = text.includes("call_full") ? "call_full" : "call_gone";
      show(view);
      setTimeout(() => { if (calls.current === view) calls.current = null; }, 4000);
      return true;
    }
    return false;
  }

  async function start(chatId: string, media: CallMedia) {
    const self = await deps.self();
    const view = newView(`pending-${Date.now()}`, chatId, "outgoing", "calling", media, self ?? "");
    if (!view || !self) return;
    show(view);
    if (!deps.support) return void endWithout(view, "unsupported");
    const s = newSession(view, chatId, self, true);
    session = s;
    s.mic = await microphone();
    if (!s.mic) return void finish(s, "microphone", false);
    let started: GroupCallRecord;
    try {
      started = await deps.core<GroupCallRecord>("call_start", { chat_id: chatId, media });
    } catch (error) {
      const text = String((error as Error)?.message ?? error);
      if (text.includes("group_call_running")) {
        // Someone started one a moment ago: join it instead (the next poll lists it).
        s.mic.getTracks().forEach((t) => t.stop());
        session = null;
        for (let i = 0; i < 8 && !calls.running[chatId]; i++) {
          deps.wake();
          await new Promise((r) => setTimeout(r, 400));
        }
        return join(chatId, media, view);
      }
      return void finish(s, /account_suspended/.test(text) ? "not_allowed" : "failed", false);
    }
    if (session !== s) return;
    s.id = started.id;
    s.me = started.participant!;
    view.id = started.id;
    update(s, { id: started.id });
    handled.add(started.id);
    await prepare(s, started);
    if (media === "video" && s.seat) await setCamera(true);
    await send(s, { kind: "join", media });
    startTone("ringback");
    s.ringTimer = setTimeout(() => {
      stopTone();
      if (session === s && !s.hadOthers) void finish(s, "nobody_joined", true);
    }, ((started.ring_seconds ?? 45) + 15) * 1000);
    deps.wake();
  }

  async function join(chatId: string, media: CallMedia, existing?: CallView) {
    const running = calls.running[chatId];
    const self = await deps.self();
    if (!running || !self) return;
    const view = existing ?? newView(running.id, chatId, "incoming", "connecting", running.media, self);
    if (!view) return;
    view.phase = "connecting";
    show(view);
    if (!deps.support) return void endWithout(view, "unsupported");
    const s = newSession(view, chatId, self, false);
    session = s;
    stopTone();
    s.mic = await microphone();
    if (!s.mic) return void finish(s, "microphone", false);
    s.me = (await deps.core<{ participant: string }>("call_participant")).participant;
    let joined: GroupCallRecord;
    try {
      joined = await deps.core<GroupCallRecord>("call_join", { call_id: running.id, participant: s.me, media });
    } catch (error) {
      s.mic.getTracks().forEach((t) => t.stop());
      session = null;
      if (!refused(view, error)) {
        view.phase = "ended";
        view.ended = "failed";
        show(view);
      }
      return;
    }
    handled.add(running.id);
    view.group!.videoFull = false;
    await prepare(s, joined);
    if (media === "video" && s.seat && view.media === "video" && wantCamera) await setCamera(true);
    await send(s, { kind: "join", media });
    deps.wake();
  }

  function endWithout(view: CallView, reason: CallEnd) {
    view.phase = "ended";
    view.ended = reason;
    show(view);
  }

  async function onSignal(o: Opened) {
    const s = session;
    if (!s || s.id !== o.call_id || s.view.phase === "ended") return;
    const sig = o.signal;
    if (sig.from === s.me || (sig.to && sig.to !== s.me)) return;
    // Another device of this account joined: the server moves the seat; the check-in ends here.
    if (o.sender_id === s.account) {
      if (sig.kind === "join") void checkIn(s);
      return;
    }
    switch (sig.kind) {
      case "transcribe":
        if (!sig.state || s.view.phase !== "active") break;
        if (sig.state === "cap") applyTranscribe(s, { type: "cap", by: sig.from, level: Number(sig.level ?? 0), power: Number(sig.power ?? 1) });
        else if (sig.section) {
          // A device not yet listed here (it just joined) still counts once the list catches up.
          if (!s.view.transcribe?.participants.includes(sig.from) && s.listed.has(sig.from)) syncTranscribe(s);
          applyTranscribe(s, { type: sig.state, by: sig.from, section: sig.section });
        }
        break;
      case "join":
        if (!s.listed.has(sig.from)) s.listed.set(sig.from, { account_id: o.sender_id, participant: sig.from, video: sig.media === "video", since: Date.now() });
        if (s.peers.has(sig.from)) closePeer(s, sig.from);
        if (s.me < sig.from) await offerTo(s, sig.from, o.sender_id).catch(() => {});
        else await send(s, { kind: "hello", to: sig.from }, o.sender_id).catch(() => {});
        void checkIn(s);
        break;
      case "hello":
        if (s.me < sig.from) await offerTo(s, sig.from, o.sender_id).catch(() => {});
        break;
      case "offer":
        if (sig.sdp) await answerOffer(s, sig.from, o.sender_id, sig.sdp).catch(() => {});
        break;
      case "answer": {
        const p = s.peers.get(sig.from);
        if (p?.offerer && sig.sdp && !p.pc.remoteDescription) {
          await p.pc.setRemoteDescription({ type: "answer", sdp: sig.sdp }).catch(() => {});
          await addPending(s, p);
        }
        break;
      }
      case "candidate": {
        if (!sig.candidate) break;
        const p = s.peers.get(sig.from);
        if (p?.pc.remoteDescription) await p.pc.addIceCandidate(sig.candidate).catch(() => {});
        else if (p) p.pending.push(sig.candidate);
        else s.early.set(sig.from, [...(s.early.get(sig.from) ?? []), sig.candidate]);
        break;
      }
      case "media": {
        const p = s.peers.get(sig.from);
        if (p) {
          p.muted = !!sig.muted;
          p.camera = !!sig.camera;
          render(s);
        }
        break;
      }
      case "leave":
        closePeer(s, sig.from);
        s.listed.delete(sig.from);
        if (![...s.listed.keys()].some((id) => id !== s.me) && s.hadOthers) s.aloneSince ??= Date.now();
        render(s);
        break;
    }
  }

  /** The poll's group calls: Join buttons, the incoming sheet, and the sheet going away. */
  async function onCalls(list: GroupCallRecord[]) {
    const self = await deps.self();
    const running: typeof calls.running = {};
    for (const c of list) {
      if (c.state === "ended" || !c.participants.length) continue;
      running[c.conversation_id] = {
        id: c.id, chatId: c.conversation_id, media: c.media === "video" ? "video" : "audio", count: c.participants.length,
        videoCount: c.participants.filter((p) => p.video).length, joined: c.joined,
      };
    }
    // Keep the store stable when nothing changed (no re-render every poll).
    if (JSON.stringify(running) !== JSON.stringify(calls.running)) calls.running = running;
    const current = calls.current;
    // The incoming sheet goes away when the call stops ringing, ends or this account joined elsewhere.
    if (current?.group && current.phase === "incoming" && (!session || session.id !== current.id)) {
      const live = list.find((c) => c.id === current.id);
      if (!live || live.state !== "ringing" || live.joined) {
        stopTone();
        calls.current = null;
      }
    }
    for (const c of list) {
      if (c.state !== "ringing" || c.joined || c.caller_id === self || handled.has(c.id)) continue;
      handled.add(c.id);
      if (deps.busy() || (calls.current && calls.current.phase !== "ended")) continue;
      const view = newView(c.id, c.conversation_id, "incoming", "incoming", c.media === "video" ? "video" : "audio", c.caller_id);
      if (!view) continue;
      view.group!.participants = c.participants.map((p) => {
        const who = deps.member(p.account_id);
        return { id: p.participant, personId: who.personId, name: who.name, video: p.video, camera: false, muted: false, state: "connected", stream: null };
      });
      view.group!.videoSeats = c.video_seats;
      view.group!.maxParticipants = c.max_participants;
      view.group!.videoFull = c.media === "video" && c.participants.filter((p) => p.video).length >= c.video_seats;
      show(view);
      startTone("ring");
    }
  }

  // ---- controls ----------------------------------------------------------------------------------
  async function setCamera(on: boolean) {
    const s = session;
    if (!s || s.view.phase === "ended") return;
    if (on) {
      if (!s.seat) {
        // Take a video seat first (the server checks they aren't all taken).
        try {
          const record = await deps.core<GroupCallRecord>("call_join", { call_id: s.id, participant: s.me, media: "video" });
          await reconcile(s, record);
        } catch (error) {
          if (String(error).includes("video_full")) deps.notify(t("calls.groupCameraFull", { count: s.view.group?.videoSeats ?? GROUP_SEATS.video }));
          return;
        }
        if (!s.seat) return;
      }
      const track = await cameraTrack(s.view.facing);
      if (!track) {
        deps.notify(t("calls.cameraNeeded"));
        return;
      }
      s.camera?.stop();
      s.camera = track;
      const devices = await navigator.mediaDevices.enumerateDevices().catch(() => []);
      update(s, { camera: true, canSwitch: devices.filter((d) => d.kind === "videoinput").length > 1, streams: { ...s.view.streams, local: new MediaStream([track]) } });
    } else {
      s.camera?.stop();
      s.camera = null;
      update(s, { camera: false, streams: { ...s.view.streams, local: null } });
    }
    for (const p of s.peers.values()) await applyVideo(s, p);
    render(s);
    void sendMedia(s);
  }

  return {
    /** This module runs the call (or its incoming sheet). */
    owns: (callId: string) => session?.id === callId || (calls.current?.group !== undefined && calls.current.id === callId),
    active: () => !!session && session.view.phase !== "ended",
    current: () => !!calls.current?.group && calls.current.phase !== "ended",
    start,
    async join(chatId: string, media: CallMedia) {
      wantCamera = true;
      await join(chatId, media);
    },
    /** The incoming sheet: Join (video calls: with the camera, or `video: false` with it off). */
    async accept(video = true) {
      const view = calls.current;
      if (!view?.group || view.phase !== "incoming") return;
      // Video full: the main button joins with audio only.
      const media: CallMedia = view.media === "video" && !view.group.videoFull ? "video" : "audio";
      wantCamera = video;
      if (!calls.running[view.chatId]) calls.running[view.chatId] = { id: view.id, chatId: view.chatId, media: view.media, count: 1, videoCount: 0, joined: false };
      await join(view.chatId, media, view);
    },
    async decline() {
      const view = calls.current;
      if (!view?.group || view.phase !== "incoming") return;
      stopTone();
      handled.add(view.id);
      calls.current = null;
    },
    async hangUp() {
      const s = session;
      if (calls.current?.group && calls.current.phase === "ended") {
        calls.current = null;
        return;
      }
      if (!s) return this.decline();
      await finish(s, "completed", true);
    },
    setMuted(muted: boolean) {
      const s = session;
      if (!s) return;
      s.mic?.getAudioTracks().forEach((t) => (t.enabled = !muted));
      s.view.muted = muted;
      render(s);
      void sendMedia(s);
    },
    setCamera,
    transcribe,
    async switchCamera() {
      const s = session;
      if (!s?.camera) return;
      update(s, { facing: s.view.facing === "user" ? "environment" : "user" });
      await setCamera(true);
    },
    onSignal,
    onCalls,
    stop() {
      if (session) void finish(session, "completed", true);
      observer?.disconnect();
      observer = null;
    },
    /** Test builds: the mesh as this device sees it. */
    debug() {
      const s = session;
      if (!s) return null;
      return {
        id: s.id, chat: s.chatId, epoch: s.epoch, me: s.me, seat: s.seat,
        peers: [...s.peers.values()].map((p) => ({ id: p.id, account: p.account, state: p.state, offerer: p.offerer, relayed: p.relayed, level: p.level, sendingVideo: !!p.senders.camera?.track })),
      };
    },
    async stats(peer: string) {
      const report = await session?.peers.get(peer)?.pc.getStats();
      const out: Record<string, unknown>[] = [];
      report?.forEach((entry) => out.push({ ...entry }));
      return out;
    },
    async keys() {
      const s = session;
      if (!s) return null;
      const participants = [s.me, ...s.peers.keys()];
      const r = await deps.core<{ media: Record<string, string> }>("call_keys", { chat_id: s.chatId, call_id: s.id, epoch_id: s.epoch, participants });
      return { me: s.me, media: r.media };
    },
  };
}
export type GroupCalls = ReturnType<typeof createGroupCalls>;
