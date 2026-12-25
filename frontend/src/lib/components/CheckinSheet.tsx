/**
 * The check-in bottom sheet (docs/specs/check-ins.md): the event or space, one line about who sees
 * it, and "I'm here". The first space check-in also asks who to tell, Nobody preselected, with an
 * opt-in notification; the answer becomes the default. Apple: CheckinViews.swift.
 */
import { useState } from "react";
import { t } from "#lib/i18n";
import { FIRST_ASK_AUDIENCE, type CheckinAudience, type CheckinSettings } from "#lib/checkins";
import type { EventItem, Person, SpaceItem } from "#lib/types";
import BottomSheet from "./BottomSheet";
import ActionIcon from "./ActionIcon";
import AudienceIcon from "./AudienceIcon";
import { useItemPicture } from "#lib/item-picture";
import { avatarSrc } from "#lib/media";
import { REFINED } from "#lib/refined";
import { pictureType, typePictureColour } from "#lib/type-pictures";
import { MainButton } from "./ActionRow";
import { SheetToggle } from "./FormSheet";
import Lucide from "./Lucide";
import TypePicture from "./TypePicture";
import "./Checkins.css";

type Target = { kind: "event"; event: EventItem } | { kind: "space"; space: SpaceItem };

interface Props {
  target: Target;
  settings: CheckinSettings;
  busy: boolean;
  /** People you met who are checked in there. */
  here?: Person[];
  onClose: () => void;
  onCheckIn: (choice: { audience: CheckinAudience; notify: boolean }) => void;
}

const AUDIENCES: { value: CheckinAudience; label: "checkins.audienceNobody" | "checkins.audienceMet" | "checkins.audienceClose";
  hint: "checkins.audienceNobodyHint" | "checkins.audienceMetHint" | "checkins.audienceCloseHint" }[] = [
  { value: "nobody", label: "checkins.audienceNobody", hint: "checkins.audienceNobodyHint" },
  { value: "met", label: "checkins.audienceMet", hint: "checkins.audienceMetHint" },
  { value: "close", label: "checkins.audienceClose", hint: "checkins.audienceCloseHint" },
];

export default function CheckinSheet({ target, settings, busy, here = [], onClose, onCheckIn }: Props) {
  const ask = target.kind === "space" && !settings.asked;
  const [audience, setAudience] = useState<CheckinAudience>(ask ? FIRST_ASK_AUDIENCE : settings.audience);
  const [notify, setNotify] = useState(ask ? false : settings.notify);
  const picture = useItemPicture(target.kind === "event" ? target.event : target.space, "feed");
  const title = target.kind === "event" ? target.event.title : target.space.title;
  const where = target.kind === "event"
    ? [target.event.date, target.event.time, target.event.venue].filter(Boolean).join(" · ")
    : target.space.address;
  if (REFINED) {
    const item = target.kind === "event" ? target.event : target.space;
    const place = target.kind === "event" ? target.event.venue || title : title;
    return <BottomSheet className="checkin-sheet refined" heading={t("checkins.areYouAt", { place })} note={target.kind === "event" && place !== title ? t("checkins.isOn", { title }) : where} data-component="CheckinSheet"
      picture={picture.src ? <img src={picture.src} alt="" onError={picture.onError} /> : <TypePicture type={picture.type} />} tint={typePictureColour(pictureType(item))} onClose={onClose}
      footer={<MainButton icon="map-pin" label={t("checkins.checkIn")} disabled={busy} onClick={() => onCheckIn({ audience, notify: audience !== "nobody" && notify })} />}>
      {here.length ? <p className="checkin-here"><span>{here.slice(0, 3).map((person) => <img key={person.id} src={avatarSrc(person)} alt="" />)}</span>{t("checkins.friendsHere", { count: here.length })}</p> : null}
      {ask ? <>
        <div className="checkin-tiles" role="radiogroup" aria-label={t("checkins.whoToTell")}>
          {AUDIENCES.map((option) => <label key={option.value} data-selected={audience === option.value ? "" : undefined}>
            <input type="radio" name="checkin-audience" value={option.value} checked={audience === option.value} aria-description={t(option.hint)} onChange={() => setAudience(option.value)} />
            {option.value === "nobody" ? <Lucide name="lock" size={28} /> : <AudienceIcon kind={option.value} size={28} />}<span>{t(option.label)}</span>
          </label>)}
        </div>
        <div className="sheet-group"><SheetToggle icon="bell" checked={notify} disabled={audience === "nobody"} onChange={setNotify} note={t("checkins.alsoNotifyHint")}>{t("checkins.alsoNotify")}</SheetToggle></div>
      </> : null}
      <p className="checkin-sheet-explain">{t(target.kind === "event" ? "checkins.eventExplain" : "checkins.spaceExplain")}</p>
    </BottomSheet>;
  }
  return (
    <BottomSheet heading={title} onClose={onClose} className="checkin-sheet" data-component="CheckinSheet"
      footer={<button type="button" className="button primary checkin-sheet-go" disabled={busy}
        onClick={() => onCheckIn({ audience, notify: audience !== "nobody" && notify })}>
        <ActionIcon name="here" size={18} />{t("checkins.imHere")}
      </button>}>
      {where ? <p className="checkin-sheet-where">{where}</p> : null}
      <p className="checkin-sheet-explain">{t(target.kind === "event" ? "checkins.eventExplain" : "checkins.spaceExplain")}</p>
      {ask ? <fieldset className="checkin-sheet-audience">
        <legend>{t("checkins.whoToTell")}</legend>
        {AUDIENCES.map((option) => (
          <label key={option.value} className="checkin-sheet-option" data-selected={audience === option.value ? "" : undefined}>
            <input type="radio" name="checkin-audience" value={option.value} checked={audience === option.value}
              onChange={() => setAudience(option.value)} />
            <span className="checkin-sheet-option-icon">
              {option.value === "nobody" ? <ActionIcon name="lock" size={18} /> : <AudienceIcon kind={option.value} size={18} />}
            </span>
            <span><strong>{t(option.label)}</strong><small>{t(option.hint)}</small></span>
          </label>
        ))}
        <label className="checkin-sheet-notify">
          <input type="checkbox" role="switch" checked={notify} disabled={audience === "nobody"}
            onChange={(event) => setNotify(event.currentTarget.checked)} />
          <span><strong>{t("checkins.alsoNotify")}</strong><small>{t("checkins.alsoNotifyHint")}</small></span>
        </label>
      </fieldset> : null}
    </BottomSheet>
  );
}
