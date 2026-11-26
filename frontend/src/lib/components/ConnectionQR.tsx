import { useEffect, useState } from "react";
import QRCode from "qrcode";
import type { Backend } from "#lib/backend/types";

export default function ConnectionQR({ connections }: { connections: NonNullable<Backend["connectionCodes"]> }) {
  const [qr, setQR] = useState("");
  const [requests, setRequests] = useState<{ id: string; name: string }[]>([]);
  const [accepting, setAccepting] = useState(false);
  const [status, setStatus] = useState("");

  useEffect(() => {
    let active = true;
    let expiry: ReturnType<typeof setTimeout>;
    let polling = false;
    const refreshQR = async () => {
      try {
        const { token, refresh_in_ms } = await connections.create();
        const image = await QRCode.toDataURL(token);
        if (!active) return;
        setQR(image);
        expiry = setTimeout(refreshQR, Math.max(1000, refresh_in_ms));
      } catch {
        if (!active) return;
        setQR("");
        setStatus("Couldn’t show your QR code. Trying again…");
        expiry = setTimeout(refreshQR, 5000);
      }
    };
    const refreshRequests = async () => {
      if (polling || !active) return;
      polling = true;
      try {
        const rows = await connections.requests();
        if (active) setRequests(rows);
      } catch { /* Retry while the QR is open. */ }
      finally { polling = false; }
    };
    void refreshQR();
    void refreshRequests();
    const poll = setInterval(refreshRequests, 2500);
    return () => { active = false; clearInterval(poll); clearTimeout(expiry); };
  }, [connections]);

  function accept(id: string) {
    setAccepting(true);
    setStatus("");
    void connections.accept(id).then(() => {
      setRequests((rows) => rows.filter((row) => row.id !== id));
      setStatus("Connected. You can now chat.");
    }).catch(() => setStatus("Couldn’t accept the request. Try again.")).finally(() => setAccepting(false));
  }

  return <div className="contact-my-qr">
    {qr ? <img src={qr} alt="My SocialHub QR code" width="156" height="156" /> : null}
    {status || !qr ? <p role="status">{status || "Opening your QR…"}</p> : null}
    {requests.map(({ id, name }) => <button key={id} type="button" className="button outline" disabled={accepting}
      onClick={() => accept(id)}>Accept request from {name}</button>)}
  </div>;
}
