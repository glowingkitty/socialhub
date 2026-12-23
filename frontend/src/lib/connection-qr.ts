/** The secret URL fragment stays on the device. Only the signed token goes to the API. */
const TOKEN = /^(v1\.[a-zA-Z0-9_-]+\.\d+\.[a-f0-9]{64}\.[a-zA-Z0-9_-]{43}|v2\.\d{1,12}\.[a-zA-Z0-9_-]{150})$/;
const KEY = /^[A-Za-z0-9_-]{43}$/;

export interface ConnectionCode {
  token: string;
  username: string;
  key?: string;
  /** The event or space the person showing the code is at (`met-default.ts` `parseMetHint`), a public id. */
  met?: string;
  /** This code's one-time key (`&o=`, Marco's decision B): opens the owner's About me once, at
   * the redemption that uses the code. Never sent anywhere but to this device's core. */
  once?: string;
}

export function connectionQrText(token: string, username: string, key?: string | null, origin = location.origin, met?: string | null, once?: string | null) {
  const fields = new URLSearchParams({ c: token });
  if (username) fields.set("u", username);
  if (key) fields.set("k", key);
  if (met) fields.set("m", met);
  if (once) fields.set("o", once);
  return new URL(`/connect#${fields}`, origin).href;
}

export function parseConnectionQr(text: string): ConnectionCode | null {
  let [token, suffix = ""] = text.trim().split("#", 2);
  if (token.startsWith("https://") || token.startsWith("http://")) {
    try {
      const url = new URL(text);
      if (url.pathname !== "/connect" || url.origin !== location.origin) return null;
      suffix = url.hash.slice(1);
      token = new URLSearchParams(suffix).get("c") ?? "";
    } catch {
      return null;
    }
  }
  if (!TOKEN.test(token)) return null;
  const params = new URLSearchParams(suffix);
  const username = /^[a-z][a-z0-9_]{2,39}$/.test(params.get("u") ?? "") ? params.get("u")! : "";
  const key = params.get("k") ?? "";
  const met = /^[es]\.[a-zA-Z0-9_.-]{1,128}$/.test(params.get("m") ?? "") ? params.get("m")! : "";
  const once = params.get("o") ?? "";
  return { token, username, ...(KEY.test(key) ? { key } : {}), ...(met ? { met } : {}), ...(KEY.test(once) ? { once } : {}) };
}
