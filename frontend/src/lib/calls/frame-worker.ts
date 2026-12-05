/// <reference lib="webworker" />
/**
 * End-to-end frame encryption for calls (docs/specs/calls.md), on top of WebRTC's DTLS-SRTP.
 *
 * Every encoded audio (and later video) frame is encrypted before it leaves the browser and
 * decrypted after it arrives, so a TURN relay or the group server only forwards ciphertext:
 *
 *   header (clear: audio 1 byte, VP8 key frame 10, VP8 delta 3) ‖ AES-256-GCM(payload, aad = header)
 *   ‖ iv (12) ‖ 0x0C ‖ key index
 *   iv = ssrc ‖ rtp timestamp ‖ (timestamp − counter mod 0xFFFF)
 *
 * The same format as Apple's frame cryptor (and LiveKit's E2EE for group calls later). Keys:
 * the shared Rust core derives one 32-byte key material per participant from the chat's MLS
 * archive key (of a hybrid post-quantum chat; the core refuses others); here it becomes the
 * 256-bit AES key with HKDF-SHA256 (salt "SocialHubCallFrameKey", 128 zero bytes of info),
 * exactly as the core's reference (`socialhub_crypto::calls`) and Apple's `keySize: 256`.
 *
 * Fails closed: a frame without the trailer, with an unknown key index or that does not
 * authenticate is dropped, never played. Messages:
 *   {type: "key", participant, index, material: ArrayBuffer}   set or rotate a key
 *   {type: "stream", direction, participant, kind, readable, writable}   legacy insertable streams
 *   {type: "peer", participant}   the other participant (receivers attached before it was known)
 *   {type: "tap", count}   tests: record the next `count` frames as received (before decryption)
 *   {type: "counts"}   tests: frames encrypted, decrypted or dropped (no content)
 * Encoded Transform (`RTCRtpScriptTransform`) passes `{direction, participant, kind}` as options.
 */
const FRAME_SALT = new TextEncoder().encode("SocialHubCallFrameKey");
const IV_LENGTH = 12;
const TAG_LENGTH = 16;

type Direction = "send" | "receive";
interface Options {
  direction: Direction;
  /** The sender's participant id (`account:join`): whose key encrypts or decrypts. */
  participant: string;
  kind: "audio" | "video";
}
/** participant → key index → AES key. */
const keys = new Map<string, Map<number, CryptoKey>>();
/** The index a sender currently encrypts with. */
const current = new Map<string, number>();
const waiters: (() => void)[] = [];
/** The other participant of the call: receivers attached before it was known use it. */
let peer = "";
let tapLeft = 0;
/** What happened to frames, per direction, kind and outcome (test builds read it; no frame content). */
const counts: Record<string, number> = {};
const count = (options: Options, what: string, frame: RTCEncodedAudioFrame | RTCEncodedVideoFrame) => {
  const name = `${options.direction}:${options.kind}:${(frame as RTCEncodedVideoFrame).type ?? "audio"}:${what}`;
  counts[name] = (counts[name] ?? 0) + 1;
};

async function frameKey(material: ArrayBuffer): Promise<CryptoKey> {
  const base = await crypto.subtle.importKey("raw", material, "HKDF", false, ["deriveKey"]);
  return crypto.subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt: FRAME_SALT, info: new Uint8Array(128) },
    base,
    { name: "AES-GCM", length: 256 },
    false,
    ["encrypt", "decrypt"],
  );
}

/** Clear bytes at the front: the Opus TOC byte, or the VP8 payload header. */
function headerLength(kind: Options["kind"], frame: RTCEncodedAudioFrame | RTCEncodedVideoFrame): number {
  if (kind === "audio") return 1;
  return (frame as RTCEncodedVideoFrame).type === "key" ? 10 : 3;
}
function rtpTimestamp(frame: RTCEncodedAudioFrame | RTCEncodedVideoFrame): number {
  const meta = frame.getMetadata() as { rtpTimestamp?: number };
  return (meta.rtpTimestamp ?? frame.timestamp) >>> 0;
}

/** A random start per sender, +1 per frame (part of the IV). */
let counter = crypto.getRandomValues(new Uint32Array(1))[0] & 0xffff;

async function encrypt(options: Options, frame: RTCEncodedAudioFrame | RTCEncodedVideoFrame, controller: TransformStreamDefaultController) {
  const index = current.get(options.participant);
  const key = index === undefined ? undefined : keys.get(options.participant)?.get(index);
  // No key yet: send nothing rather than anything readable.
  if (!key || index === undefined) return count(options, "nokey", frame);
  const data = new Uint8Array(frame.data);
  const header = Math.min(headerLength(options.kind, frame), data.length);
  const ssrc = frame.getMetadata().synchronizationSource ?? 0;
  const timestamp = rtpTimestamp(frame);
  const iv = new Uint8Array(IV_LENGTH);
  const view = new DataView(iv.buffer);
  view.setUint32(0, ssrc >>> 0);
  view.setUint32(4, timestamp);
  view.setUint32(8, (timestamp - (counter % 0xffff)) >>> 0);
  counter = (counter + 1) >>> 0;
  const sealed = new Uint8Array(
    await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: data.subarray(0, header), tagLength: 128 }, key, data.subarray(header)),
  );
  const out = new Uint8Array(header + sealed.length + IV_LENGTH + 2);
  out.set(data.subarray(0, header), 0);
  out.set(sealed, header);
  out.set(iv, header + sealed.length);
  out[out.length - 2] = IV_LENGTH;
  out[out.length - 1] = index;
  frame.data = out.buffer;
  controller.enqueue(frame);
  count(options, "ok", frame);
}

async function decrypt(options: Options, frame: RTCEncodedAudioFrame | RTCEncodedVideoFrame, controller: TransformStreamDefaultController) {
  const data = new Uint8Array(frame.data);
  if (tapLeft > 0) {
    tapLeft--;
    self.postMessage({ type: "tap", participant: options.participant, kind: options.kind, frameType: (frame as RTCEncodedVideoFrame).type ?? null, frame: data.slice().buffer });
  }
  const header = headerLength(options.kind, frame);
  if (data.length < header + TAG_LENGTH + IV_LENGTH + 2 || data[data.length - 2] !== IV_LENGTH) return count(options, "short", frame);
  const index = data[data.length - 1];
  const key = keys.get(options.participant || peer)?.get(index);
  if (!key) return count(options, "nokey", frame);
  const ivStart = data.length - 2 - IV_LENGTH;
  try {
    const plain = new Uint8Array(
      await crypto.subtle.decrypt(
        { name: "AES-GCM", iv: data.subarray(ivStart, data.length - 2), additionalData: data.subarray(0, header), tagLength: 128 },
        key,
        data.subarray(header, ivStart),
      ),
    );
    const out = new Uint8Array(header + plain.length);
    out.set(data.subarray(0, header), 0);
    out.set(plain, header);
    frame.data = out.buffer;
    controller.enqueue(frame);
    count(options, "ok", frame);
  } catch {
    // Not encrypted for this call, or tampered with: dropped.
    count(options, "fail", frame);
  }
}

function pipe(options: Options, readable: ReadableStream, writable: WritableStream) {
  const run = options.direction === "send" ? encrypt : decrypt;
  // One frame at a time keeps their order (WebCrypto is asynchronous).
  readable
    .pipeThrough(new TransformStream({ transform: (frame, controller) => run(options, frame, controller) }))
    .pipeTo(writable)
    .catch(() => {});
}

// Encoded Transform: Chrome, Safari, Firefox.
(self as unknown as { onrtctransform: ((event: Event & { transformer: { options: Options; readable: ReadableStream; writable: WritableStream } }) => void) | null }).onrtctransform = (event) => {
  const { options, readable, writable } = event.transformer;
  pipe(options, readable, writable);
};

self.onmessage = async (event: MessageEvent) => {
  const m = event.data;
  if (m.type === "key") {
    const ring = keys.get(m.participant) ?? new Map<number, CryptoKey>();
    ring.set(m.index, await frameKey(m.material));
    // Keep the last four indexes so frames in flight during a rotation still open.
    for (const old of [...ring.keys()].filter((i) => i !== m.index).slice(0, -3)) ring.delete(old);
    keys.set(m.participant, ring);
    current.set(m.participant, m.index);
    self.postMessage({ type: "key-set", participant: m.participant, index: m.index });
    for (const resolve of waiters.splice(0)) resolve();
  } else if (m.type === "stream") {
    pipe({ direction: m.direction, participant: m.participant, kind: m.kind }, m.readable, m.writable);
  } else if (m.type === "peer") {
    peer = m.participant;
  } else if (m.type === "tap") {
    tapLeft = m.count;
  } else if (m.type === "counts") {
    self.postMessage({ type: "counts", counts: { ...counts } });
  } else if (m.type === "forget") {
    keys.clear();
    current.clear();
    peer = "";
  }
};
