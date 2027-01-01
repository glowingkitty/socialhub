// The drawings that explain privacy and architecture, 600 px wide with text that stays readable on a
// phone. Drawn by readme-pictures.mjs in light and dark. Check a sentence against the code and
// docs/legal/privacy-policy.md before changing it.
const LIGHT = { page: "#fbeee6", ink: "#2a1710", sub: "#5c4033", accent: "#9a4426", card: "#fff9f5", brown: "#f3d3c3", rust: "#ecb79b", green: "#cbe4d0", blue: "#cbdef2", purple: "#e6d2ec" };
const DARK = { page: "#1b1410", ink: "#fff1e7", sub: "#f0e0d4", accent: "#f6b18e", card: "#2b201b", brown: "#5a3326", rust: "#8a4a32", green: "#2c4a34", blue: "#2a4766", purple: "#53305a" };

/** Helpers bound to one theme. */
function kit(dark, icon) {
  const c = dark ? DARK : LIGHT;
  const frame = (...rows) => `<div style="width:600px;padding:26px 18px;border-radius:28px;background:${c.page};color:${c.ink};display:flex;flex-direction:column;gap:18px;font-size:19.5px;line-height:1.35">${rows.join("")}</div>`;
  /** A device, a server or a person: a round picture with a name and one line. */
  const stop = (name, tint, title, text = "", size = 76) => `<div style="flex:1;min-width:0;text-align:center"><div style="width:${size}px;height:${size}px;margin:0 auto 10px;border-radius:50%;background:${c[tint]};display:grid;place-items:center">${icon(name, size * .46)}</div>
    <div data-fit style="font-size:20.5px;line-height:1.25;font-weight:600">${title}</div>${text ? `<div data-fit style="font-size:19px;color:${c.sub};padding-top:4px">${text}</div>` : ""}</div>`;
  const arrow = (name = "lock", back = false) => `<div style="flex:none;width:44px;height:76px;display:flex;align-items:center;color:${c.accent};position:relative"><svg width="44" height="20" viewBox="0 0 44 20" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" style="${back ? "transform:scaleX(-1)" : ""}"><path d="M3 10h38M33 3l8 7-8 7"/></svg>${name ? `<div style="position:absolute;left:0;right:0;top:2px;display:grid;place-items:center">${icon(name, 22, 2.3)}</div>` : ""}</div>`;
  const flow = (...parts) => `<div style="display:flex;align-items:flex-start">${parts.join("")}</div>`;
  /** One fact, across the whole picture. */
  const fact = (name, text, tint = "card") => `<div style="display:flex;align-items:center;gap:14px;padding:14px 16px;border-radius:20px;background:${c[tint]}"><span style="color:${tint === "card" ? c.accent : c.ink}">${icon(name, 26)}</span><span data-fit style="flex:1;text-wrap:balance">${text}</span></div>`;
  const box = (tint, title, text = "", name = "") => `<div style="flex:1;min-width:0;padding:13px 13px;border-radius:20px;background:${c[tint]}">${name ? `<div style="padding-bottom:8px">${icon(name, 26)}</div>` : ""}<div data-fit style="font-size:20.5px;line-height:1.25;font-weight:600">${title}</div>${text ? `<div data-fit style="font-size:19px;color:${c.sub};padding-top:4px">${text}</div>` : ""}</div>`;
  const row = (...parts) => `<div style="display:flex;gap:10px">${parts.join("")}</div>`;
  const line = (name, text) => `<div style="display:flex;align-items:center;justify-content:center;gap:9px;color:${c.accent};font-weight:500">${icon(name, 21, 2.3)}<span>${text}</span></div>`;
  const list = (tint, name, title, items) => `<div style="flex:1;min-width:0;padding:18px 16px;border-radius:22px;background:${c[tint]}"><div style="display:flex;align-items:center;gap:10px;font-size:20px;font-weight:600;padding-bottom:12px">${icon(name, 26)}<span>${title}</span></div>${items.map((item) => `<div data-fit style="padding:9px 0;border-top:1px solid color-mix(in srgb,currentColor 18%,transparent)">${item}</div>`).join("")}</div>`;
  return { frame, stop, arrow, flow, fact, box, row, line, list };
}

export const DIAGRAMS = {
  message: (dark, icon) => {
    const { frame, stop, arrow, flow, fact } = kit(dark, icon);
    return frame(
      flow(stop("smartphone", "brown", "Your device", "Encrypts it"), arrow(), stop("server", "green", "Our server", "Passes it on, can’t read it"), arrow(), stop("smartphone", "brown", "Their device", "Opens it")),
      fact("trash-2", "Deleted from our server after 30 days, delivered or not."));
  },
  scan: (dark, icon) => {
    const { frame, stop, arrow, flow, fact } = kit(dark, icon);
    return frame(
      flow(stop("qr-code", "brown", "Your code", "Carries a fingerprint of your key"), arrow("scan-line"), stop("shield-check", "rust", "Their device", "Do key and fingerprint match?"), arrow("", true), stop("server", "green", "Our server", "Hands over your key")),
      fact("check", "They match: you’re connected, right away."),
      fact("x", "They don’t: the app stops. So our server can’t swap your key."));
  },
  devices: (dark, icon) => {
    const { frame, box, row, fact, line } = kit(dark, icon);
    return frame(
      line("smartphone", "A new device gets in with one of these"),
      row(box("brown", "A device you use", "Approve it there", "scan-line"), box("brown", "Passkey", "If you made one", "user-check"), box("brown", "Password", "Plus a code, usually by email", "keyboard")),
      fact("lock", "Our server only has your key locked. We never get your password.", "green"),
      fact("bell", "You get an alert when a new device signs in."));
  },
  picture: (dark, icon) => {
    const { frame, stop, arrow, flow, fact } = kit(dark, icon);
    return frame(
      flow(stop("image", "brown", "Your device", "Checks it: a face, no nudity"), arrow(), stop("server", "green", "Our server", "Gets it encrypted, and that the check passed"), arrow(), stop("users", "brown", "People you’ve met", "Their devices open it")),
      fact("shield-check", "The picture goes to no outside service."),
      fact("qr-code", "Your code opens a small version, so whoever scans it sees who you are."));
  },
  posts: (dark, icon) => {
    const { frame, stop, arrow, flow, fact } = kit(dark, icon);
    return frame(
      flow(stop("smartphone", "brown", "Your device", "Locks the post and makes a key for it"), arrow(), stop("server", "green", "Our server", "Keeps both locked, can’t read them"), arrow(), stop("users", "brown", "People you chose", "Their devices unlock it")),
      fact("lock", "The key is locked once for each person who may see it."),
      fact("eye", "Our server sees who posted, liked or answered, and when.", "green"));
  },
  public: (dark, icon) => {
    const { frame, box, row, fact, line } = kit(dark, icon);
    return frame(
      fact("image", "A picture in a public post or event. Hidden details, like the place, are removed on your device.", "brown"),
      line("server", "Before others see it, our server sends"),
      row(box("purple", "A fingerprint", "To Arachnid Shield: known abuse pictures?"), box("blue", "A copy", "To Sightengine: made by AI, or nudity?"), box("green", "A copy and text", "To Jev: against our rules?")),
      fact("user-round", "Public profile picture: only the fingerprint, never a copy."));
  },
  overview: (dark, icon) => {
    const { frame, box, row, line } = kit(dark, icon);
    return frame(
      row(box("brown", "iPhone, iPad, Mac, Watch", "SwiftUI"), box("brown", "Web app", "React, in the browser"), box("brown", "Terminal", "For developers")),
      row(box("rust", "Shared core, on your device", "Rust. Keys, encryption, sign-in and syncing")),
      line("lock", "Private things are encrypted on your device"),
      row(box("green", "Server", "Rust. Accounts, public content, passing on encrypted data"), box("green", "Worker", "Rust. Reminders, deleting what has expired")),
      row(box("blue", "PostgreSQL", "Records"), box("blue", "Dragonfly", "Limits, short-term data"), box("blue", "File storage", "Encrypted and public files")));
  },
  server: (dark, icon) => {
    const { frame, row, list } = kit(dark, icon);
    return frame(row(
      list("green", "eye", "It can see", ["Who is connected with whom", "Who writes to or calls whom, and when", "Who is in which group", "Who posted, liked or answered, and when", "Your email address, if you sign up", "Everything public"]),
      list("rust", "lock", "It can’t read", ["What you write in chats", "What you say in calls", "Your notes about people", "Where you met", "Your private posts", "Your private picture"])));
  },
};
