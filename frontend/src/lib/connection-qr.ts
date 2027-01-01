/** The secret URL fragment stays on the device. Only the signed token goes to the API. */
const TOKEN = /^(v1\.[a-zA-Z0-9_-]+\.\d+\.[a-f0-9]{64}\.[a-zA-Z0-9_-]{43}|v2\.\d{1,12}\.[a-zA-Z0-9_-]{150})$/;
const KEY = /^[A-Za-z0-9_-]{43}$/;

export interface ConnectionCode {
  token: string;
  username: string;
  key?: string;
  /** The event or space the person showing the code is at (`met-default.ts` `parseMetHint`), a public id. */
  met?: string;
  /** They chose the place themselves: it wins over this device's own default. Without `met` it is not public and follows encrypted. */
  picked?: boolean;
}

export function connectionQrText(token: string, username: string, key?: string | null, origin = location.origin, met?: string | null, picked = false) {
  const fields = new URLSearchParams({ c: token });
  if (username) fields.set("u", username);
  if (key) fields.set("k", key);
  if (met) fields.set("m", met);
  if (picked) fields.set("p", "1");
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
  return { token, username, ...(KEY.test(key) ? { key } : {}), ...(met ? { met } : {}), ...(params.get("p") === "1" ? { picked: true } : {}) };
}
