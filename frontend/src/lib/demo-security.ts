/**
 * Settings → Security in the fixture demo (docs/specs/account-security.md): two sample devices
 * and credential actions that only change this page's state. The re-authentication step is
 * shown once like on a real account (any 6-digit code confirms it). The app-lock PIN uses
 * WebCrypto here; the real build hashes it in the shared core (Argon2id).
 * Apple counterpart: SecurityCopy.demoDevices in apple/SocialHubKit/Sources/SocialHubKit/LiveSecurity.swift.
 */
import { t } from "#lib/i18n";
import type { AppLockPinBackend, SecondFactor, SecurityBackend, SecurityDevice, SecurityPasskey } from "./backend/types";

const DAY = 86_400_000;
function sample(now = Date.now()): SecurityDevice[] {
  return [
    { id: "demo-this", label: t("settings.securityThisDevice"), platform: "this", created_at: new Date(now - 12 * DAY).toISOString(), last_seen_at: new Date(now).toISOString(), current: true },
    { id: "demo-iphone", label: "iPhone", platform: "iphone", created_at: new Date(now - 4 * DAY).toISOString(), last_seen_at: new Date(now - 3_600_000).toISOString(), current: false },
  ];
}
const state = {
  devices: null as SecurityDevice[] | null, recovery: false, confirmedUntil: 0, passkeys: [] as SecurityPasskey[],
  backupCount: 0,
  factor: "email" as SecondFactor, authenticator: false, pendingAuthenticator: false,
};
/** Throws until "Confirm it’s you" was done in this page. */
export const demoConfirmed = () => confirmed();
const confirmed = () => {
  if (Date.now() > state.confirmedUntil) throw new Error("403: reauthentication_required");
};
const KEY_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

export const demoSecurity: SecurityBackend = {
  mode: () => "demo",
  async devices() {
    state.devices ??= sample();
    return state.devices;
  },
  async signOut(id) {
    state.devices = (state.devices ?? sample()).filter((device) => device.id !== id || device.current);
  },
  async signOutOthers() {
    const before = (state.devices ?? sample()).length;
    state.devices = (state.devices ?? sample()).filter((device) => device.current);
    return before - state.devices.length;
  },
  async useOnly() {}, // the example has no plans to end
  async reauthOptions() {
    return { methods: ["email"], email: "you@example.org" };
  },
  async sendReauthCode() {
    return { verification_id: "demo" };
  },
  async reauth(proof) {
    if (proof.method !== "passkey" && !/^\d{6}$/.test(proof.code)) throw new Error("403: invalid_verification");
    state.confirmedUntil = Date.now() + 10 * 60_000;
  },
  async changePassword(password) {
    confirmed();
    if (password.length < 12) throw new Error("password_too_short_min_12");
  },
  async recoveryKey() {
    return state.recovery;
  },
  async createRecoveryKey() {
    confirmed();
    state.recovery = true;
    const bytes = crypto.getRandomValues(new Uint8Array(52));
    const text = Array.from(bytes, (b) => KEY_ALPHABET[b % 32]).join("");
    return text.match(/.{1,4}/g)!.join("-");
  },
  async removeRecoveryKey() {
    confirmed();
    state.recovery = false;
  },
  async addPasskey() {
    confirmed();
    state.passkeys.push({ id: crypto.randomUUID(), name: null });
  },
  async passkeys() {
    return [...state.passkeys];
  },
  async renamePasskey(id, name) {
    confirmed();
    state.passkeys = state.passkeys.map((passkey) => passkey.id === id ? { id, name } : passkey);
  },
  async removePasskey(id) {
    confirmed();
    state.passkeys = state.passkeys.filter((passkey) => passkey.id !== id);
  },
  async backupCodeCount() {
    return state.backupCount;
  },
  async replaceBackupCodes() {
    confirmed();
    state.backupCount = 5;
    return Array.from({ length: state.backupCount }, () => {
      const code = Array.from(crypto.getRandomValues(new Uint8Array(52)), (b) => KEY_ALPHABET[b % 32]).join("");
      return "B-" + code.match(/.{1,4}/g)!.join("-");
    });
  },
  async protection() {
    return {
      secondFactor: state.factor, authenticatorEnrolled: state.authenticator, passkeys: state.passkeys.length,
      recoveryKey: state.recovery, createdAt: new Date(Date.now() - 12 * DAY).toISOString(), hasConnections: true, email: "you@example.org",
    };
  },
  async setSecondFactor(method, password) {
    if (method === "off") {
      confirmed();
      if (!password || password.length < 12) throw new Error("wrong_password");
    }
    if (method === "authenticator" && !state.authenticator) throw new Error("409: authenticator_not_enrolled");
    state.factor = method;
  },
  async startAuthenticator() {
    state.pendingAuthenticator = true;
    // A sample setup key (not a real account secret).
    const secret = "JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP";
    return { secret, uri: `otpauth://totp/SocialHub:you%40example.org?secret=${secret}&issuer=SocialHub&algorithm=SHA1&digits=6&period=30` };
  },
  async confirmAuthenticator(code) {
    if (!state.pendingAuthenticator || !/^\d{6}$/.test(code)) throw new Error("403: invalid_authenticator_code");
    state.authenticator = true;
    state.pendingAuthenticator = false;
  },
};

const b64 = (bytes: ArrayBuffer | Uint8Array) => btoa(String.fromCharCode(...new Uint8Array(bytes)));
const unb64 = (text: string) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
async function derive(pin: string, salt: Uint8Array) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(pin), "PBKDF2", false, ["deriveBits"]);
  return crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt: salt as BufferSource, iterations: 310_000 }, key, 256);
}
export const demoAppLockPin: AppLockPinBackend = {
  async hash(pin) {
    if (!/^\d{6,12}$/.test(pin)) throw new Error("invalid_pin");
    const salt = crypto.getRandomValues(new Uint8Array(16));
    return { salt: b64(salt), hash: b64(await derive(pin, salt)) };
  },
  async verify(pin, stored) {
    if (!/^\d{6,12}$/.test(pin)) return false;
    return b64(await derive(pin, unb64(stored.salt))) === stored.hash;
  },
  async delay(failures) {
    return Math.min(3600, Math.max(0, failures - 4) * 30);
  },
};
