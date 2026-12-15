/**
 * Content notifications (docs/specs/push-notifications.md "Content notifications"): opening the
 * preview another device sealed to this browser, and the wording of every content notification.
 *
 * A classic script without imports: the service worker loads it with `importScripts`, the page
 * imports it for the flow specs, and the unit spec runs it in Node. It sets
 * `self.SocialHubNotify` (or `globalThis.SocialHubNotify`).
 *
 * HPKE (RFC 9180) Base mode: DHKEM(X25519, HKDF-SHA256), HKDF-SHA256, AES-128-GCM,
 * info "socialhub-notification-v1", empty AAD. Wire: b64url(enc(32) || ciphertext).
 * WebCrypto only (X25519 deriveBits, HMAC-SHA256, AES-GCM). The Rust core seals; the Apple
 * extension opens the same way (shared vectors: tests/unit/notification-seal.vectors.json).
 */
(function (root) {
  "use strict";
  const subtle = root.crypto.subtle;
  const utf8 = (text) => new TextEncoder().encode(text);
  const INFO = utf8("socialhub-notification-v1");
  const concat = (...parts) => {
    const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
    let at = 0;
    for (const p of parts) {
      out.set(p, at);
      at += p.length;
    }
    return out;
  };
  const i2osp = (value, length) => {
    const out = new Uint8Array(length);
    for (let i = length - 1; i >= 0; i--, value >>= 8) out[i] = value & 0xff;
    return out;
  };
  const KEM_SUITE = concat(utf8("KEM"), i2osp(0x0020, 2));
  const HPKE_SUITE = concat(utf8("HPKE"), i2osp(0x0020, 2), i2osp(0x0001, 2), i2osp(0x0001, 2));
  const V1 = utf8("HPKE-v1");

  function fromB64url(text) {
    const clean = String(text).replace(/-/g, "+").replace(/_/g, "/").replace(/=+$/, "");
    return Uint8Array.from(atob(clean + "===".slice((clean.length + 3) % 4)), (c) => c.charCodeAt(0));
  }
  function toB64url(bytes) {
    let s = "";
    for (const b of bytes) s += String.fromCharCode(b);
    return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  async function hmac(key, data) {
    // An empty salt is HashLen zero bytes (RFC 5869), the same HMAC key.
    const raw = key.length ? key : new Uint8Array(32);
    const k = await subtle.importKey("raw", raw, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
    return new Uint8Array(await subtle.sign("HMAC", k, data));
  }
  const labeledExtract = (suite, salt, label, ikm) => hmac(salt, concat(V1, suite, utf8(label), ikm));
  /** One HKDF-Expand block is enough: every output here is at most 32 bytes. */
  async function labeledExpand(suite, prk, label, info, length) {
    const t = await hmac(prk, concat(i2osp(length, 2), V1, suite, utf8(label), info, new Uint8Array([1])));
    return t.slice(0, length);
  }

  /** The AES key and nonce for one sealed message (sequence 0). */
  async function keySchedule(dh, enc, recipientPublic, info) {
    const prk = await labeledExtract(KEM_SUITE, new Uint8Array(0), "eae_prk", dh);
    const shared = await labeledExpand(KEM_SUITE, prk, "shared_secret", concat(enc, recipientPublic), 32);
    const pskIdHash = await labeledExtract(HPKE_SUITE, new Uint8Array(0), "psk_id_hash", new Uint8Array(0));
    const infoHash = await labeledExtract(HPKE_SUITE, new Uint8Array(0), "info_hash", info);
    const context = concat(new Uint8Array([0]), pskIdHash, infoHash);
    const secret = await labeledExtract(HPKE_SUITE, shared, "secret", new Uint8Array(0));
    const key = await labeledExpand(HPKE_SUITE, secret, "key", context, 16);
    const nonce = await labeledExpand(HPKE_SUITE, secret, "base_nonce", context, 12);
    return { key: await subtle.importKey("raw", key, "AES-GCM", false, ["encrypt", "decrypt"]), nonce };
  }
  const x25519Public = (raw) => subtle.importKey("raw", raw, { name: "X25519" }, true, []);

  /**
   * Opens a sealed preview. `privateKey`: this device's X25519 CryptoKey (deriveBits);
   * `publicKey`: its raw 32 bytes. Throws when it can't be opened.
   */
  async function open(privateKey, publicKey, sealed, options) {
    const bytes = typeof sealed === "string" ? fromB64url(sealed) : sealed;
    if (bytes.length < 32 + 16) throw new Error("sealed preview too short");
    const enc = bytes.slice(0, 32);
    const dh = new Uint8Array(await subtle.deriveBits({ name: "X25519", public: await x25519Public(enc) }, privateKey, 256));
    const info = (options && options.info) || INFO;
    const aad = (options && options.aad) || new Uint8Array(0);
    const { key, nonce } = await keySchedule(dh, enc, publicKey, info);
    return new Uint8Array(await subtle.decrypt({ name: "AES-GCM", iv: nonce, additionalData: aad }, key, bytes.slice(32)));
  }

  /** Seals to a raw X25519 public key (the core does this for real sends; tests use it here). */
  async function seal(publicKey, plaintext, options) {
    const pair = await subtle.generateKey({ name: "X25519" }, true, ["deriveBits"]);
    const enc = new Uint8Array(await subtle.exportKey("raw", pair.publicKey));
    const dh = new Uint8Array(await subtle.deriveBits({ name: "X25519", public: await x25519Public(publicKey) }, pair.privateKey, 256));
    const info = (options && options.info) || INFO;
    const aad = (options && options.aad) || new Uint8Array(0);
    const { key, nonce } = await keySchedule(dh, enc, publicKey, info);
    const data = typeof plaintext === "string" ? utf8(plaintext) : plaintext;
    const ct = new Uint8Array(await subtle.encrypt({ name: "AES-GCM", iv: nonce, additionalData: aad }, key, data));
    return toB64url(concat(enc, ct));
  }

  const name = (value, max) => (typeof value === "string" && value.trim() ? value.trim().slice(0, max) : null);
  /** The preview's fields, or null when it can't be opened or isn't a v1 preview. */
  async function openPreview(privateKey, publicKey, sealed) {
    if (!privateKey || !publicKey || typeof sealed !== "string" || !sealed) return null;
    try {
      const json = JSON.parse(new TextDecoder().decode(await open(privateKey, publicKey, sealed)));
      if (!json || json.v !== 1) return null;
      const from = name(json.from, 80);
      if (!from) return null;
      return { from, group: name(json.group, 80), text: name(json.text, 200), post: name(json.post, 100) };
    } catch {
      return null;
    }
  }

  const opaque = (value) => (typeof value === "string" && /^[A-Za-z0-9_-]{1,64}$/.test(value) ? value : null);
  const postHref = (post, comments) =>
    post ? `/profile/own/posts/${encodeURIComponent(post)}?comments=${comments ? 1 : 0}#posts` : "/?panel=profile:me";

  /**
   * What one content push shows: `{title, body, tag?, data}`. `kind`: "message", "like",
   * "comment", "call" or "missed"; `push`: the push payload's object for it; `preview`: the opened
   * preview or null (generic wording); `known`: a chat name from this device, if any (calls).
   * Same texts as the Apple app (spec "Texts (both apps)"). `tr(key, english, values)`: the
   * texts in the UI language (reminder-sw.js `translator`, `notifications.<key>` messages);
   * without it the English texts written here.
   */
  const english = (key, text, values) => text.replace(/\{(\w+)\}/g, (match, name) => (values && name in values ? String(values[name]) : match));
  function format(kind, push, preview, known, translate) {
    const tr = typeof translate === "function" ? translate : english;
    const p = push && typeof push === "object" ? push : {};
    if (kind === "message") {
      const chat = opaque(p.chat);
      const group = p.group === true;
      const data = { chat, kind: "message" };
      const message = opaque(p.message_id);
      if (chat && message) data.href = `/chats?panel=chat:${encodeURIComponent(chat)}&message=${encodeURIComponent(message)}#chats`;
      if (!preview) return { title: group ? tr("newMessageGroup", "New message in a group") : tr("newMessage", "New message"), body: "", data };
      const text = preview.text || tr("newMessage", "New message");
      if (group) return { title: preview.group || tr("groupFallback", "Group"), body: tr("groupMessageBody", "{name}: {text}", { name: preview.from, text }), data };
      return { title: preview.from, body: text, data };
    }
    if (kind === "like") {
      const post = opaque(p.post);
      const count = Number.isInteger(p.count) && p.count > 1 ? p.count : 1;
      const others = count - 1;
      const title = !preview
        ? tr("likeGeneric", "Someone liked your post")
        : others > 0
          ? tr("likeFromOthers", others === 1 ? "{name} and {count} other liked your post" : "{name} and {count} others liked your post", { name: preview.from, count: others })
          : tr("likeFrom", "{name} liked your post", { name: preview.from });
      const body = preview && preview.post ? tr("quotedPost", "“{post}”", { post: preview.post }) : "";
      return { title, body, tag: `like-${post || "post"}`, renotify: true, data: { href: postHref(post, false) } };
    }
    if (kind === "comment") {
      const post = opaque(p.post);
      const comment = opaque(p.comment);
      const data = { href: postHref(post, true) };
      const tag = `comment-${comment || post || "post"}`;
      if (!preview) return { title: tr("commentGeneric", "New comment on your post"), body: "", tag, data };
      const on = preview.post ? tr("commentOn", "On “{post}”", { post: preview.post }) : "";
      const body = [preview.text || "", on].filter(Boolean).join("\n");
      return { title: tr("commentFrom", "{name} commented on your post", { name: preview.from }), body, tag, data };
    }
    const video = p.media === "video";
    const who = (preview && preview.from) || known || "";
    const chat = typeof p.chat === "string" ? p.chat : null;
    const call = typeof p.id === "string" ? p.id : null;
    // Group calls (docs/specs/calls.md "Group calls"): "Lena is calling Climbing crew".
    if (p.group === true) {
      const group = (preview && preview.group) || known || "";
      const from = (preview && preview.from) || "";
      const media = video ? tr("callMediaVideo", "video call") : tr("callMediaVoice", "voice call");
      if (kind === "missed") {
        return {
          title: group ? tr("missedGroupCallIn", "Missed group {media} in {group}", { media, group }) : tr("missedGroupCall", "Missed group {media}", { media }),
          body: tr("missedBody", "Tap to open the chat."),
          tag: `call-missed-${call}`,
          data: { chat },
        };
      }
      return {
        title: from && group ? tr("callingGroup", "{name} is calling {group}", { name: from, group }) : group ? tr("callingGroupOnly", "Group call in {group}", { group }) : tr("incomingGroupCall", "Incoming group call"),
        body: tr("groupCallBody", "End-to-end encrypted group {media}. Open SocialHub to join.", { media }),
        tag: `call-${call}`,
        requireInteraction: true,
        renotify: true,
        data: { chat, call },
      };
    }
    if (kind === "missed") {
      return {
        title: who
          ? (video ? tr("missedVideoFrom", "Missed video call from {name}", { name: who }) : tr("missedVoiceFrom", "Missed voice call from {name}", { name: who }))
          : tr("callMissed", "Missed call"),
        body: tr("missedBody", "Tap to open the chat."),
        tag: `call-missed-${call}`,
        data: { chat },
      };
    }
    return {
      title: who ? tr("callingFrom", "{name} is calling", { name: who }) : tr("callIncoming", "Incoming call"),
      body: video ? tr("callBodyVideo", "End-to-end encrypted video call. Open SocialHub to answer.") : tr("callBodyVoice", "End-to-end encrypted voice call. Open SocialHub to answer."),
      tag: `call-${call}`,
      requireInteraction: true,
      renotify: true,
      data: { chat, call },
    };
  }

  root.SocialHubNotify = { open, seal, openPreview, format, fromB64url, toB64url, INFO };
})(typeof self !== "undefined" ? self : globalThis);
