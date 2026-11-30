/**
 * Text of the rotating connection QR. The server-signed token comes first. After `#` (a
 * fragment: never sent anywhere) follow the account username (`u=`, so the scanner can name
 * them; guests have no username and leave it out, their name is only inside the encrypted
 * profile) and their private-profile key (`k=`, docs/specs/private-profile.md): with it the
 * scanner decrypts what they share and prefills the new contact. The server only ever sees the
 * token, and only ciphertext of the profile. Old codes without `k` still connect.
 */
const TOKEN = /^v1\.[a-zA-Z0-9_-]+\.\d+\.[a-f0-9]{64}\.[a-zA-Z0-9_-]{43}$/;
const KEY = /^[A-Za-z0-9_-]{43}$/;

export function connectionQrText(token: string, username: string, key?: string | null) {
  const fields = [username ? `u=${username}` : "", key ? `k=${key}` : ""].filter(Boolean);
  return fields.length ? `${token}#${fields.join("&")}` : token;
}

export function parseConnectionQr(text: string): { token: string; username: string; key?: string } | null {
  const [token, suffix = ""] = text.trim().split("#", 2);
  if (!TOKEN.test(token)) return null;
  const params = new URLSearchParams(suffix);
  const username = /^[a-z][a-z0-9_]{2,39}$/.test(params.get("u") ?? "") ? params.get("u")! : "";
  const key = params.get("k") ?? "";
  return KEY.test(key) ? { token, username, key } : { token, username };
}
