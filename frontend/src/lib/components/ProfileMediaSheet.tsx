import { useId, type ChangeEvent } from "react";
import { PROFILE_PHOTO_ACCEPT } from "#lib/demo-post-media";
import { REJECTION_TEXT, useProfileImagePicker, type ProfileImageKind } from "#lib/profile-images";
import { useBackgroundPicker, type BackgroundKind } from "#lib/profile-backgrounds";
import { AiLabel } from "./MediaBadges";
import PersonIcon from "./PersonIcon";
import PostSheet from "./PostSheet";
import ProfileBackgroundPicker from "./ProfileBackgroundPicker";
import "./ProfileMediaSheet.css";

export type ProfileMediaKind = "picture" | "background";

const AUDIENCE: Record<ProfileImageKind, string> = {
  private: "Private · seen by people you’ve met",
  public: "Public · seen by everyone",
};

/**
 * Own profile (owner request, 30 Nov 2026): tapping your profile picture or your background opens
 * this sheet with the private and the public one side by side, each with Replace (the same
 * prepare, crop and check pipeline as signup and Edit profile), Reposition (backgrounds) and
 * Remove, or Add when empty. Bottom sheet on phones, a centred card on wide screens; close
 * button, Esc and swipe down close it. Native: ProfileMediaSheet.swift.
 */
export default function ProfileMediaSheet({ kind, name, onClose }: { kind: ProfileMediaKind; name?: string; onClose: () => void }) {
  const titleId = useId();
  const title = kind === "picture" ? "Profile pictures" : "Backgrounds";
  return (
    <PostSheet label={title} closeLabel={`Close ${title.toLowerCase()}`} onClose={onClose}>
      <div className={`profile-media-sheet ${kind}`} data-component="ProfileMediaSheet">
        <h2 id={titleId} data-component="ProfileMediaSheet">{title}</h2>
        <div className="pms-slots" data-component="ProfileMediaSheet">
          {kind === "picture"
            ? (["private", "public"] as const).map((k) => <PictureSlot key={k} kind={k} />)
            : (["private", "public"] as const).map((k) => <BackgroundSlot key={k} kind={k} name={name} />)}
        </div>
      </div>
    </PostSheet>
  );
}

function BackgroundSlot({ kind, name }: { kind: BackgroundKind; name?: string }) {
  const picker = useBackgroundPicker(kind);
  return (
    <ProfileBackgroundPicker compact kind={kind} state={picker.state} name={name}
      onChoose={(file) => void picker.choose(file)} onSave={(crop) => void picker.save(crop)}
      onReposition={picker.reposition} onRemove={() => void picker.remove()} onCancel={picker.reset} />
  );
}

/** One profile picture slot: preview, audience, Replace/Add, Remove; the chosen photo is checked on "Use this photo". */
function PictureSlot({ kind }: { kind: ProfileImageKind }) {
  const id = useId();
  const picker = useProfileImagePicker(kind);
  const { state } = picker;
  const preview = "preview" in state ? state.preview : undefined;
  const busy = state.step === "preparing" || state.step === "checking";
  const alt = kind === "private" ? "Your private photo" : "Your public photo";
  function picked(event: ChangeEvent<HTMLInputElement>) {
    const file = event.currentTarget.files?.[0];
    event.currentTarget.value = "";
    if (file) void picker.choose(file);
  }
  return (
    <section className={`pms-picture ${kind}`} aria-labelledby={`${id}-title`} data-step={state.step} data-component="ProfileMediaSheet">
      <h3 id={`${id}-title`} data-component="ProfileMediaSheet">{AUDIENCE[kind]}</h3>
      <div className="pms-avatar" data-component="ProfileMediaSheet">
        {preview ? (
          <img src={preview} alt={alt} className={state.step === "checking" ? "checking" : ""} data-component="ProfileMediaSheet" />
        ) : (
          <span className="pms-empty" aria-hidden="true" data-component="ProfileMediaSheet"><PersonIcon /></span>
        )}
        {state.step === "done" && state.ai ? <AiLabel compact className="pms-ai" /> : null}
        {state.step === "checking" ? <span className="pms-spinner" aria-hidden="true" data-component="ProfileMediaSheet" /> : null}
      </div>
      <p className="pms-status" role="status" data-component="ProfileMediaSheet">
        {state.step === "preparing" ? "Preparing your photo…" : state.step === "checking" ? "Checking your photo…" : state.step === "done" ? (state.ai ? "Saved. Labelled “AI generated”." : "Saved.") : ""}
      </p>
      {state.step === "rejected" ? <p className="pms-error" role="alert" data-component="ProfileMediaSheet">{REJECTION_TEXT[state.reason]}</p> : null}
      <div className="pms-actions" data-component="ProfileMediaSheet">
        {state.step === "chosen" ? (
          <>
            <button type="button" className="button primary" onClick={() => void picker.save()} data-component="ProfileMediaSheet">Use this photo</button>
            <button type="button" className="button outline" onClick={picker.reset} data-component="ProfileMediaSheet">Cancel</button>
          </>
        ) : (
          <label className={["button", state.step === "empty" ? "primary" : "outline", busy ? "disabled" : ""].filter(Boolean).join(" ")} data-component="ProfileMediaSheet">
            <span aria-hidden="true">{state.step === "done" ? "Replace" : state.step === "rejected" ? "Choose another" : "Add"}</span>
            <input type="file" accept={PROFILE_PHOTO_ACCEPT} className="sr-only" disabled={busy}
              aria-label={kind === "private" ? "Choose a private photo" : "Choose a public photo"} onChange={picked} />
          </label>
        )}
        {state.step === "done" ? (
          <button type="button" className="button outline" onClick={() => void picker.remove()} aria-label={`Remove ${kind} photo`} data-component="ProfileMediaSheet">Remove</button>
        ) : null}
        {state.step === "rejected" ? <button type="button" className="button outline" onClick={picker.reset} data-component="ProfileMediaSheet">Cancel</button> : null}
      </div>
    </section>
  );
}
