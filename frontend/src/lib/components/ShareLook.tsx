import { useEffect, useRef, useState } from "react";
import { openScannedCode } from "#lib/add-handoff";
import { checkinState, loadCheckins } from "#lib/checkin-state";
import { demo } from "#lib/demo";
import { t, type PlainMessageKey } from "#lib/i18n";
import { pictureSrc } from "#lib/media";
import { ownMeetingPlace } from "#lib/met-context";
import { decodeImageFile } from "#lib/qr-scanner";
import { useStore } from "#lib/store";
import { pictureType } from "#lib/type-pictures";
import type { MeetingPlace } from "#lib/types";
import { useQrCamera, type QrCameraState } from "#lib/use-qr-camera";
import ActionRow from "./ActionRow";
import AddSomeoneSheet from "./AddSomeoneSheet";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import TypePicture from "./TypePicture";
import "./ShareLook.css";

interface Props {
  name: string;
  /** The code as ShareProfile makes it; empty while it is being prepared. */
  qr: string;
  qrAlt: string;
  /** Milliseconds until the code showed (read by tests). */
  qrMs?: number;
  status: string;
  /** Tapping the code copies the connection link (accounts and guests, as before). */
  onCopyCode?: () => void;
  /** Absent for guests, who have no profile link. */
  onShare?: () => void;
  shareBusy?: boolean;
  /** People waiting to be confirmed. */
  pending: number;
  onPending: () => void;
  onClose: () => void;
  /** Before the own code shows; false keeps Scan (a guest who gave no name). */
  onWantCode?: () => Promise<boolean>;
  backLabel: string;
  /** Previews: a fixed place (null: none) and the first view. */
  place?: MeetingPlace | null;
  start?: "code" | "scan";
}

const CAMERA_NOTE: Partial<Record<QrCameraState, PlainMessageKey>> = {
  off: "addContact.cameraOff", starting: "addContact.cameraOpening", decoder: "addContact.decoderFailed",
  denied: "profile.scanCameraDenied", busy: "profile.scanCameraBusy",
};

/** Where the app knows you are: your check-in, else the joined event that is on now. */
function MeetingCard({ place }: { place: MeetingPlace }) {
  const event = place.eventId ? demo.events.find((item) => item.id === place.eventId) : undefined;
  const item = event ?? demo.spaces.find((space) => space.id === place.spaceId);
  const src = item?.image ? (item.live ? item.image : pictureSrc(`${event ? "event" : "space"}/${item.id}`, item.image)) : undefined;
  const [broken, setBroken] = useState("");
  return <div className="share-meeting" data-testid="share-meeting">
    <span className="share-meeting-picture">
      {src && broken !== src ? <img src={src} alt="" onError={() => setBroken(src)} /> : <TypePicture type={pictureType(item ?? {})} />}
    </span>
    <span className="share-meeting-text"><small>{t("profile.meetingHere")}</small><strong>{place.name}</strong></span>
  </div>;
}

/** The camera in the place of the code, with the ways out when it can't open. */
function ScanFrame({ active, onCode }: { active: boolean; onCode: (text: string) => boolean }) {
  const video = useRef<HTMLVideoElement>(null);
  const [attempt, setAttempt] = useState(0);
  const camera = useQrCamera(video, active, attempt, onCode);
  const retry = !["off", "starting", "live", "insecure", "unsupported"].includes(camera);
  return <div className="share-square share-camera" data-camera={camera}>
    <video ref={video} autoPlay playsInline muted aria-label={t("addContact.a11yCameraPreview")} />
    {camera === "live" ? null : <div className="share-camera-state">
      <Lucide name="camera" size={30} />
      <p role="status">{t(CAMERA_NOTE[camera] ?? "addContact.cameraUnavailablePhoto")}</p>
      {retry ? <button type="button" onClick={() => setAttempt((count) => count + 1)}>{t("addContact.cameraRetry")}</button> : null}
    </div>}
    {["top left", "top right", "bottom left", "bottom right"].map((corner) => <span key={corner} aria-hidden="true" className={`share-corner ${corner}`} />)}
  </div>;
}

/** "Share my profile" in the refined design (docs/ui/refined, `R2Connect`, `PhScan`). The code itself comes from ShareProfile. */
export default function ShareLook({ name, qr, qrAlt, qrMs, status, onCopyCode, onShare, shareBusy, pending, onPending, onClose, backLabel, onWantCode, place, start = "code" }: Props) {
  useStore();
  const [view, setView] = useState(start);
  const [adding, setAdding] = useState(false);
  const [photoNote, setPhotoNote] = useState("");
  const [reading, setReading] = useState(false);
  const photo = useRef<HTMLInputElement>(null);
  const scanning = view === "scan";
  const here = place === undefined ? ownMeetingPlace() : place;
  useEffect(() => { if (place === undefined && !checkinState.loaded) void loadCheckins(); }, []);

  async function readPhoto(file: File) {
    setReading(true);
    setPhotoNote("");
    const text = await decodeImageFile(file).catch(() => null);
    setReading(false);
    if (!text || !openScannedCode(text)) setPhotoNote(t("profile.scanPhotoNoCode"));
  }
  async function show(next: "code" | "scan") {
    if (next === "code" && onWantCode && !(await onWantCode())) return;
    setPhotoNote("");
    setView(next);
  }
  const image = qr ? <img src={qr} alt={qrAlt} className="qr" data-qr-ms={qrMs} /> : null;
  const note = scanning ? photoNote : status;
  return <section className="share-look" aria-label={t("profile.shareProfile")} data-component="ShareLook" data-view={view}>
    <div className="share-shape" aria-hidden="true" />
    <RoundButton icon="x" label={t("profile.a11yCloseShare")} aria-description={t("profile.a11yBackTo", { label: backLabel })} size={52} iconSize={24} className="share-close" onClick={onClose} />
    <div className="share-switch" role="group" aria-label={t("profile.a11yShareSwitch")}>
      <button type="button" aria-pressed={!scanning} onClick={() => void show("code")}><Lucide name="qr-code" size={19} />{t("profile.shareMyCode")}</button>
      <button type="button" aria-pressed={scanning} onClick={() => void show("scan")}><Lucide name="scan-line" size={19} />{t("profile.shareScan")}</button>
    </div>
    <div className="share-body">
      {scanning ? <ScanFrame active={!adding} onCode={openScannedCode} /> : <div className="share-square share-code">
        {!image ? <span className="share-preparing">{t("profile.preparingQr")}</span>
          : onCopyCode ? <button type="button" aria-label={t("profile.a11yCopyConnectionLink")} onClick={onCopyCode}>{image}</button> : image}
      </div>}
      <h1>{scanning ? t("profile.scanTheirCode") : name}</h1>
      {here ? <MeetingCard place={here} /> : null}
      <div className="share-actions">
        <ActionRow
          start={{ icon: "user-plus", label: t("addContact.addWithoutScanning"), onClick: () => setAdding(true) }}
          main={scanning
            ? { icon: "image", label: t("profile.scanFromPhoto"), disabled: reading, onClick: () => photo.current?.click() }
            : { icon: "share-2", label: t("profile.shareLink"), disabled: shareBusy, hidden: !onShare, onClick: onShare }}
          end={onShare || scanning ? <span className="share-eye-place" aria-hidden="true" /> : undefined} />
        <input ref={photo} type="file" accept="image/*" hidden data-testid="scan-photo" onChange={(event) => {
          const file = event.currentTarget.files?.[0];
          event.currentTarget.value = "";
          if (file) void readPhoto(file);
        }} />
      </div>
      <p role="status" className="share-note">{note}</p>
      {pending ? <button type="button" className="share-pending" onClick={onPending}>{t("profile.pendingMet", { count: pending })}</button> : null}
    </div>
    {adding ? <AddSomeoneSheet onClose={() => setAdding(false)} /> : null}
  </section>;
}
