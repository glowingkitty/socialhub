import { t } from "#lib/i18n";
import { useEffect, useRef, useState } from "react";
import { backend } from "#lib/backend";
import { parseContactLink, sameAccount } from "#lib/contact-links";
import { demo, draftFromContact, emptyDraft } from "#lib/demo";
import { initials } from "#lib/contact-cards";
import { useStore } from "#lib/store";
import type { SavedContact } from "#lib/types";
import { constrainSquare, profileHandle, profileLink, type ProfilePlatform, type ProfileScreenshot, type Square } from "#lib/signal-import/profile-screenshot";
import "./ProfileScreenshotImport.css";

interface Props {
  onBack: () => void;
  onClose: () => void;
  onboarding?: boolean;
}

const PLATFORM_NAMES = { instagram: "Instagram", tiktok: "TikTok" } as const;

export default function ProfileScreenshotImport({ onBack, onClose, onboarding }: Props) {
  useStore();
  const title = useRef<HTMLHeadingElement>(null);
  const picker = useRef<HTMLInputElement>(null);
  const resources = useRef<{ image: ImageBitmap; preview: string }>(null);
  const pending = useRef<AbortController>(null);
  const [platform, setPlatform] = useState<ProfilePlatform>("instagram");
  const [profile, setProfile] = useState<ProfileScreenshot>();
  const [picture, setPicture] = useState<{ width: number; height: number; url: string }>();
  const [crop, setCrop] = useState<Square>();
  const [usePhoto, setUsePhoto] = useState(false);
  const [name, setName] = useState("");
  const [handle, setHandle] = useState("");
  const [ownerId, setOwnerId] = useState("");
  const [working, setWorking] = useState(false);
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState<"added" | "updated">();
  const [error, setError] = useState("");

  function release() {
    pending.current?.abort();
    pending.current = null;
    resources.current?.image.close();
    if (resources.current) URL.revokeObjectURL(resources.current.preview);
    resources.current = null;
  }

  useEffect(() => release, []);
  useEffect(() => { title.current?.focus({ preventScroll: true }); }, [picture, working, saved]);

  const cleanedHandle = profileHandle(handle);
  const account = cleanedHandle ? parseContactLink(profileLink(platform, cleanedHandle)) : null;
  const exact = account ? demo.contacts.filter((entry) => entry.accounts?.some((existing) => sameAccount(account, existing))) : [];
  const matches = exact.length ? exact : demo.contacts.filter((entry) =>
    !!name.trim() && entry.name.trim().toLocaleLowerCase() === name.trim().toLocaleLowerCase());
  const owner = matches.find((entry) => entry.id === ownerId);
  const maySave = !!account && (exact.length === 0 || !!owner);

  async function choose(file: File) {
    release();
    setPicture(undefined);
    setProfile(undefined);
    setCrop(undefined);
    setSaved(undefined);
    setUsePhoto(false);
    setHandle("");
    setName("");
    setOwnerId("");
    setError("");
    setWorking(true);
    const controller = new AbortController();
    pending.current = controller;
    try {
      if (file.size > 25 * 1024 * 1024) throw Error();
      const image = await createImageBitmap(file);
      if (controller.signal.aborted || image.width * image.height > 32_000_000) {
        image.close();
        controller.signal.throwIfAborted();
        throw Error();
      }
      const preview = URL.createObjectURL(file);
      resources.current = { image, preview };
      setPicture({ width: image.width, height: image.height, url: preview });
      const { inspectProfileScreenshot } = await import("#lib/signal-import/read-profile-screenshot");
      const result = await inspectProfileScreenshot(image, controller.signal);
      controller.signal.throwIfAborted();
      setProfile(result);
      setName(result.name);
      setHandle(result.handle);
      if (result.crop) {
        setCrop(result.crop);
        setUsePhoto(true);
      }
    } catch {
      if (!controller.signal.aborted) setError(resources.current ? t("addContact.screenshotReadFailed") :
        t("addContact.screenshotFileTypes"));
    } finally {
      if (!controller.signal.aborted) setWorking(false);
    }
  }

  function adjust(x: number, y: number, size: number) {
    if (!picture) return;
    setCrop(constrainSquare({ x, y, size }, picture.width, picture.height));
    setUsePhoto(true);
  }

  async function save() {
    if (!account || !maySave || saving) return;
    setSaving(true);
    setError("");
    try {
      const draft = owner ? draftFromContact(owner) : emptyDraft();
      if (!owner) {
        draft.name = name.trim() || `@${cleanedHandle}`;
        draft.importSource = "screenshot";
      }
      if (!draft.accounts.some((entry) => sameAccount(account, entry))) {
        draft.accounts.push({ ...account, id: crypto.randomUUID(), addedAt: new Date().toISOString(), via: "typed" });
      }
      if (!draft.photoId && crop && usePhoto && resources.current) {
        const { cropScreenshot } = await import("#lib/signal-import/read-profile-screenshot");
        draft.photo = await cropScreenshot(resources.current.image, crop);
      }
      await backend().contacts.importLocal(draft, owner?.id);
      release();
      setPicture(undefined);
      setProfile(undefined);
      setSaved(owner ? "updated" : "added");
    } catch {
      setError(t("addContact.screenshotSaveFailed"));
    } finally {
      setSaving(false);
    }
  }

  function matchOption(entry: SavedContact) {
    return <label key={entry.id}>
      <input type="radio" name="screenshot-contact-match" checked={entry.id === ownerId} onChange={() => setOwnerId(entry.id)} />
      {entry.name}
    </label>;
  }

  const size = crop?.size ?? (picture ? Math.min(picture.width, picture.height) * .23 : 0);
  return (
    <section className="signal-import contact-import screenshot-import" aria-labelledby="signal-import-title">
      <header>
        <h1 id="signal-import-title" ref={title} tabIndex={-1}>{saved ? t("addContact.importComplete") : picture && !working ? t("addContact.screenshotReview") : t("addContact.screenshotImport")}</h1>
        <button type="button" disabled={saving} onClick={onClose}>{saved ? t("common.done") : onboarding ? t("interests.skipForNow") : t("common.close")}</button>
      </header>
      {saved ? <p className="contact-import-success" role="status">{t(saved === "updated" ? "addContact.screenshotUpdated" : "addContact.screenshotAdded")}</p> : <>
        <p className="contact-import-lead">{t("addContact.screenshotIntro")}</p>
        <div className="screenshot-platform" role="group" aria-label={t("addContact.screenshotApp")}>
          <span>{t("addContact.screenshotApp")}</span>
          {(["instagram", "tiktok"] as const).map((option) => (
            <button type="button" key={option} className={platform === option ? "signal-primary" : ""}
              aria-pressed={platform === option} disabled={saving} onClick={() => {
                setPlatform(option);
                setOwnerId("");
              }}>{PLATFORM_NAMES[option]}</button>
          ))}
        </div>
        <input ref={picker} hidden type="file" accept="image/png,image/jpeg,image/webp" onChange={(event) => {
          const file = event.currentTarget.files?.[0];
          event.currentTarget.value = "";
          if (file) void choose(file);
        }} />
        <button className="signal-primary screenshot-picker" type="button" disabled={saving || working} onClick={() => picker.current?.click()}>{picture ? t("addContact.screenshotChooseAnother") : t("addContact.screenshotChoose")}</button>
        {working && <p role="status">{t("addContact.screenshotReading")}</p>}
        {picture && !working && <form className="screenshot-review" onSubmit={(event) => { event.preventDefault(); void save(); }}>
          <div className="screenshot-fields">
            <label>{t("profile.nameLabel")} <input value={name} onChange={(event) => { setName(event.currentTarget.value); setOwnerId(""); }} maxLength={100} /></label>
            <label>{t("addContact.screenshotUsername")} <input value={handle} onChange={(event) => { setHandle(event.currentTarget.value); setOwnerId(""); }} required maxLength={31} autoCapitalize="none" spellCheck={false} /></label>
          </div>
          {!!profile?.lines.length && <details>
            <summary>{t("addContact.screenshotRecognizedText")}</summary>
            <ul>{profile.lines.map((line) => <li key={line}>{line}</li>)}</ul>
          </details>}
          {!!matches.length && <fieldset className="screenshot-matches">
            <legend>{t("addContact.screenshotMatches")}</legend>
            {!exact.length && <label><input type="radio" name="screenshot-contact-match" checked={!owner} onChange={() => setOwnerId("")} /> {t("addContact.screenshotNewContact")}</label>}
            {matches.map(matchOption)}
          </fieldset>}
          <details className="screenshot-photo">
            <summary>{t("addContact.screenshotPhoto")}</summary>
            {!owner?.photoId ? <>
              <p>{t("addContact.screenshotCropHint")}</p>
              <button type="button" className="screenshot-crop" aria-label={t("addContact.screenshotSelectCrop")}
                style={{ width: `min(100%, 22rem, ${360 * picture.width / picture.height}px)` }} onClick={(event) => {
                const rect = event.currentTarget.getBoundingClientRect();
                const x = event.detail ? (event.clientX - rect.x) * picture.width / rect.width : picture.width / 2;
                const y = event.detail ? (event.clientY - rect.y) * picture.height / rect.height : picture.height * .25;
                adjust(x, y, size);
              }}>
                <img src={picture.url} alt={t("addContact.screenshotSelected")} />
                {crop && usePhoto && <span aria-hidden="true" style={{
                  left: `${(crop.x - crop.size / 2) / picture.width * 100}%`,
                  top: `${(crop.y - crop.size / 2) / picture.height * 100}%`,
                  width: `${crop.size / picture.width * 100}%`,
                  height: `${crop.size / picture.height * 100}%`,
                }} />}
              </button>
              {crop && <div className="screenshot-crop-controls">
                <label>{t("addContact.screenshotHorizontal")} <input type="range" min={size / 2} max={picture.width - size / 2} value={crop.x} onChange={(event) => adjust(event.currentTarget.valueAsNumber, crop.y, size)} /></label>
                <label>{t("addContact.screenshotVertical")} <input type="range" min={size / 2} max={picture.height - size / 2} value={crop.y} onChange={(event) => adjust(crop.x, event.currentTarget.valueAsNumber, size)} /></label>
                <label>{t("addContact.screenshotCropSize")} <input type="range" min={Math.min(24, picture.width, picture.height)} max={Math.min(picture.width, picture.height)} value={size} onChange={(event) => adjust(crop.x, crop.y, event.currentTarget.valueAsNumber)} /></label>
                <label><input type="checkbox" checked={usePhoto} onChange={(event) => setUsePhoto(event.currentTarget.checked)} /> {t("addContact.screenshotKeepCrop")}</label>
              </div>}
            </> : <p>{t("addContact.screenshotKeepExisting")}</p>}
          </details>
          <div className="screenshot-save">
            <span className="contact-import-avatar" aria-hidden="true">{initials(name || handle || "?")}</span>
            <button type="submit" className="signal-primary" disabled={!maySave || saving}>{owner ? t("addContact.screenshotUpdateContact") : t("shell.sectionAddContact")}</button>
          </div>
        </form>}
      </>}
      {error && <p role="alert" className="signal-error">{error}</p>}
      <button type="button" className="signal-change-source" disabled={saving} onClick={onBack}>{t("addContact.changeSource")}</button>
    </section>
  );
}
