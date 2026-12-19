/**
 * The check-in banner at the very top of People (docs/specs/check-ins.md): "Your event is on now –
 * did you arrive?" or "You're near xHain – did you arrive?", with Check in and Not now (hidden for
 * today). Check in opens the event or space in the check-in sheet. Apple: CheckinViews.swift.
 */
import { t } from "#lib/i18n";
import type { Banner } from "#lib/checkins";
import ActionIcon from "./ActionIcon";
import "./Checkins.css";

interface Props {
  banner: Banner;
  onCheckIn: () => void;
  onNotNow: () => void;
}

export default function CheckinBanner({ banner, onCheckIn, onNotNow }: Props) {
  const text = banner.kind === "event" ? t("checkins.bannerEvent") : t("checkins.bannerSpace", { space: banner.space.title });
  const place = banner.kind === "event" ? banner.event.title : banner.space.title;
  return (
    <section className="checkin-banner" data-component="CheckinBanner" data-kind={banner.kind} aria-label={text}>
      <span className="checkin-banner-icon"><ActionIcon name="here" size={22} /></span>
      <div className="checkin-banner-text">
        <p className="checkin-banner-title">{text}</p>
        <p className="checkin-banner-place">{place}</p>
      </div>
      <div className="checkin-banner-actions">
        <button type="button" className="button outline" onClick={onNotNow}>{t("checkins.notNow")}</button>
        <button type="button" className="button primary" onClick={onCheckIn}>
          <ActionIcon name="here" size={18} />{t("checkins.checkIn")}
        </button>
      </div>
    </section>
  );
}
