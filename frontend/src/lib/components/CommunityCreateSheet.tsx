import { useEffect, useRef, useState, type FormEvent } from "react";
import BottomSheet from "./BottomSheet";
import { publishes, upgradeFromError } from "#lib/upgrade";
import { LiveUpgradeSheet } from "./UpgradeSheet";
import { friendlyError } from "#lib/backend/errors";
import type { CommunityDraft, GroupPhoto } from "#lib/backend/types";
import { prepareProfilePhoto } from "#lib/demo-post-media";
import { t, useLanguage } from "#lib/i18n";
import ContactImageCrop from "./ContactImageCrop";
import { circleContext } from "#lib/circles";
import { demo } from "#lib/demo";
import { distanceMetres, knownCity } from "#lib/places";
import type { GeoPoint } from "#lib/types";
import ActionIcon from "./ActionIcon";
import Icon from "./Icon";
import ImageUpload from "./ImageUpload";
import "./CommunityCreateSheet.css";

interface Props {
  spaces: ({ id: string; title: string } & Partial<GeoPoint>)[];
  initialSpace?: string;
  onCreate: (draft: CommunityDraft, photo?: GroupPhoto) => Promise<{ id: string; channelId: string }>;
  onCreated: (result: { id: string; channelId: string }) => void;
  onClose: () => void;
}

/**
 * Hosting a community needs Plus (docs/specs/subscriptions.md): a Free account gets the upgrade
 * sheet instead of the form (decided once when it opens).
 */
export default function CommunityCreateSheet(props: Props) {
  const [upgrade] = useState(() => !publishes());
  if (upgrade) return <LiveUpgradeSheet request={{ kind: "plan", reason: "community" }} onClose={props.onClose} />;
  return <CommunityCreateForm {...props} />;
}

function CommunityCreateForm({ spaces, initialSpace, onCreate, onCreated, onClose }: Props) {
  useLanguage();
  const form = useRef<HTMLFormElement>(null);
  const [id] = useState(() => crypto.randomUUID());
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [joinMode, setJoinMode] = useState<CommunityDraft["join_mode"]>("open");
  const [linked, setLinked] = useState(initialSpace ? [initialSpace] : []);
  const [query, setQuery] = useState("");
  const [file, setFile] = useState<File>();
  const [photo, setPhoto] = useState<GroupPhoto>();
  const [preview, setPreview] = useState<string>();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => {
    if (!photo) {
      setPreview(undefined);
      return;
    }
    const url = URL.createObjectURL(photo.thumb);
    setPreview(url);
    return () => URL.revokeObjectURL(url);
  }, [photo]);

  useEffect(() => {
    const sheet = form.current?.closest("dialog");
    const viewport = window.visualViewport;
    if (!sheet || !viewport) return;
    function resize() {
      if (!sheet || !viewport) return;
      sheet.style.setProperty("--community-viewport-height", `${viewport.height}px`);
      sheet.style.bottom = `${Math.max(0, window.innerHeight - viewport.height - viewport.offsetTop)}px`;
    }
    resize();
    viewport.addEventListener("resize", resize);
    viewport.addEventListener("scroll", resize);
    return () => {
      viewport.removeEventListener("resize", resize);
      viewport.removeEventListener("scroll", resize);
    };
  }, []);

  const anchor = spaces.find(space => space.id === initialSpace);
  const city = knownCity(circleContext(demo.me).city);
  const center = anchor?.latitude !== undefined && anchor.longitude !== undefined
    ? { latitude: anchor.latitude, longitude: anchor.longitude } : city;
  const distance = (space: Props["spaces"][number]) =>
    center && space.latitude !== undefined && space.longitude !== undefined
      ? distanceMetres(center, { latitude: space.latitude, longitude: space.longitude }) : Number.MAX_VALUE;
  const term = query.trim().toLocaleLowerCase();
  const matches = spaces.filter(space => !term || space.title.toLocaleLowerCase().includes(term))
    .sort((a, b) => Number(linked.includes(b.id)) - Number(linked.includes(a.id)) ||
      distance(a) - distance(b) || a.title.localeCompare(b.title));
  const shown = term ? matches : matches.slice(0, Math.max(5, linked.length));

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (busy || !title.trim()) return;
    setBusy(true);
    setError("");
    try {
      onCreated(await onCreate({
        id, title, description, join_mode: joinMode, space_ids: linked,
        ...(initialSpace && linked.includes(initialSpace) ? { space_id: initialSpace } : {}),
      }, photo));
    } catch (failure) {
      setBusy(false);
      // 402 plan_required: the upgrade sheet opens over the form; what was typed stays.
      if (upgradeFromError(failure, "community")) return;
      setError(friendlyError(failure, t("groups.communityCreateError")));
    }
  }

  return (
    <BottomSheet className="community-create-sheet" heading={t("groups.newCommunity")}
      dragToDismiss closeDisabled={busy} onClose={onClose}>
      <form ref={form} onSubmit={submit}>
        <label>{t("groups.communityName")}<input autoComplete="off" required maxLength={60} value={title} onChange={event => setTitle(event.target.value)} /></label>
        <div className="community-create-photo">
          {preview ? <img src={preview} alt={t("groups.a11yPhoto")} /> :
            <span aria-hidden="true"><Icon name="people" width={28} height={28} /></span>}
          <ImageUpload className="button outline" label={t("groups.choosePhoto")} component="CommunityCreateSheet" disabled={busy} onChoose={setFile}>
            {photo ? t("groups.changePhoto") : t("groups.addAPhoto")}
          </ImageUpload>
          {photo && <button className="text-button" type="button" onClick={() => setPhoto(undefined)} disabled={busy}>{t("common.remove")}</button>}
        </div>
        <label>{t("groups.communityDescription")}<textarea rows={2} maxLength={400} value={description} onChange={event => setDescription(event.target.value)} /></label>
        <fieldset>
          <legend>{t("groups.communityAdmission")}</legend>
          <label><input type="radio" name="community-admission" checked={joinMode === "open"} onChange={() => setJoinMode("open")} />{t("groups.communityOpen")}</label>
          <label><input type="radio" name="community-admission" checked={joinMode === "approval"} onChange={() => setJoinMode("approval")} />{t("groups.communityApproval")}</label>
        </fieldset>
        <fieldset>
          <legend>{t("groups.communitySpaces")}</legend>
          <input type="search" aria-label={t("groups.communityFindSpace")} placeholder={t("groups.communityFindSpace")} value={query} onChange={event => setQuery(event.target.value)} />
          <div className="community-space-results">
            {shown.map(space => <button key={space.id} type="button" className="community-space-option"
              aria-pressed={linked.includes(space.id)} onClick={() => setLinked(list => list.includes(space.id)
                ? list.filter(id => id !== space.id) : [...list, space.id])}>
              <span>{space.title}</span>
              {linked.includes(space.id) && <ActionIcon name="select" size={18} />}
            </button>)}
          </div>
          {!shown.length && <p>{t("groups.communityNoSpaces")}</p>}
        </fieldset>
        {error && <p role="alert">{error}</p>}
        <button className="button primary" type="submit" disabled={busy || !title.trim()}>{busy ? t("groups.creating") : t("groups.communityCreate")}</button>
      </form>
      {file && <ContactImageCrop file={file} shape="picture" label={t("groups.cropPhoto")} onCancel={() => setFile(undefined)}
        onSave={async cropped => {
          try {
            setPhoto(await prepareProfilePhoto(new File([cropped], "community-photo.jpg", { type: "image/jpeg" })));
            setError("");
          } catch (failure) {
            setError(friendlyError(failure, t("groups.communityCreateError")));
          } finally {
            setFile(undefined);
          }
        }} />}
    </BottomSheet>
  );
}
