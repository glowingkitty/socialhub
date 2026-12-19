/**
 * "At 40C3 now" / "At xHain now" at the very top of People (docs/specs/check-ins.md): your own
 * check-in with "I left", then the people here: people you've met first, then by shared
 * interests. Never a position: cards only say "at the event" / "at the space". Apple:
 * CheckinViews.swift.
 */
import { t } from "#lib/i18n";
import { formatTime } from "#lib/i18n/format";
import type { Person } from "#lib/types";
import ActionIcon from "./ActionIcon";
import AudienceIcon from "./AudienceIcon";
import ProfileCard from "./ProfileCard";
import "./Checkins.css";

interface Props {
  kind: "event" | "space";
  place: string;
  /** The own check-in's end, when checked in here. */
  until?: number | string | null;
  people: (Person & { met?: boolean })[];
  /** Everyone checked in here besides you (event: includes people without a public profile). */
  count?: number;
  busy?: boolean;
  onLeave?: () => void;
  onOpen: (id: string) => void;
}

export default function HereNow({ kind, place, until, people, count, busy, onLeave, onOpen }: Props) {
  const hidden = Math.max(0, (count ?? people.length) - people.length);
  const caption = t(kind === "event" ? "checkins.atTheEvent" : "checkins.atTheSpace");
  return (
    <section className="here-now" data-component="HereNow" data-kind={kind} aria-label={t("checkins.hereNow", { place })}>
      <h2 className="here-now-title"><ActionIcon name="here" size={18} />{t("checkins.hereNow", { place })}</h2>
      {until != null && onLeave ? <div className="here-now-own">
        <span>{t("checkins.youreHereUntil", { time: formatTime(new Date(until)) })}</span>
        <button type="button" className="button outline" disabled={busy} onClick={onLeave}>
          <ActionIcon name="leave" size={16} />{t("checkins.iLeft")}
        </button>
      </div> : null}
      {people.length ? <div className="here-now-grid">
        {people.map((person) => (
          <div key={person.id} className="here-now-person" data-person-id={person.id} data-met={person.met ? "" : undefined}>
            <ProfileCard person={person} firstNameOnly compact onOpen={() => onOpen(person.id)} />
            <p className="here-now-caption">
              {person.met ? <AudienceIcon kind="met" size={13} /> : null}{caption}
            </p>
          </div>
        ))}
      </div> : kind === "event" ? <p className="here-now-empty">{t("checkins.nobodyElse")}</p> : null}
      {kind === "event" && hidden > 0 ? <p className="here-now-hidden">{t("checkins.othersHidden", { count: hidden })}</p> : null}
    </section>
  );
}
