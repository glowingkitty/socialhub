/**
 * Home for someone without an account (docs/specs/home.md, boards PhHomeVa, PhHomeVb, PhHomeZ): what
 * is on nearby, and eight pictures that set the app's interest filter. Nothing below changes before
 * "Apply filters". What was chosen is seen and changed in the filter menu only.
 */
import { useId, useState, type CSSProperties, type ReactNode } from "react";
import { demo } from "#lib/demo";
import { bringPeople } from "#lib/home/actions";
import type { VisitorPlan } from "#lib/home/core";
import { homeCityName } from "#lib/home/data";
import { homePicks, pickedInterests, setPicks, TILES, type Topics } from "#lib/home/picks";
import { eventById, eventLine, pickNames, spaceLine, tileLabel } from "#lib/home/texts";
import { formatList } from "#lib/i18n/format";
import { t } from "#lib/i18n";
import { openHowItWorks } from "#lib/how-it-works";
import { interestKeysOf, interestLabel } from "#lib/interests";
import { interestIcon } from "#lib/interest-icons";
import { topicColour, type PictureType } from "#lib/type-pictures";
import type { Person } from "#lib/types";
import { ActionCard, EventCard, ItemRow, PeopleArt, PersonTile, SpaceCard } from "./HomeCards";
import { HomeSection } from "./HomeSection";
import LandingHeader from "./LandingHeader";
import Lucide from "./Lucide";
import PeopleWhere from "./PeopleWhere";
import TypePicture from "./TypePicture";
import "./HomeStart.css";

const PICKER = "home-picker";
const toPicker = () => document.getElementById(PICKER)?.scrollIntoView({ block: "center", behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth" });

/** "Crafts: what exactly?": finer topics of one picture, those that exist near the city. */
function TopicRow({ tile, ids, chosen, onToggle }: { tile: PictureType; ids: string[]; chosen: string[]; onToggle: (id: string) => void }) {
  const title = useId();
  return <div className="home-topics" style={{ "--topic": topicColour(tile) } as CSSProperties}><div>
    <h3 id={title}>{t("home.topicsOf", { name: tileLabel(tile) })}</h3>
    <div role="group" aria-labelledby={title}>
      {ids.map((id) => {
        const on = chosen.includes(id);
        return <button key={id} type="button" aria-pressed={on} data-topic={id} onClick={() => onToggle(id)}>
          <Lucide name={interestIcon(id)} size={22} /><span>{interestLabel(id)}</span>
          {on ? <span className="home-tile-check"><Lucide name="check" size={18} stroke={3} /></span> : null}
        </button>;
      })}
    </div>
  </div></div>;
}

export function InterestPicker({ near = {} }: { /** Per picture, the topics near the city. */ near?: Topics }) {
  /** In the order they were tapped: the last two show their finer topics. */
  const [chosen, setChosen] = useState<PictureType[]>([]);
  const [topics, setTopics] = useState<Topics>({});
  const open = chosen.slice(-2).filter((tile) => near[tile]?.length);
  const [where, setWhere] = useState(false);
  const toggle = (tile: PictureType) => {
    if (chosen.includes(tile)) setTopics((all) => ({ ...all, [tile]: [] }));
    setChosen((list) => list.includes(tile) ? list.filter((other) => other !== tile) : [...list, tile]);
  };
  const toggleTopic = (tile: PictureType, id: string) => setTopics((all) => {
    const list = all[tile] ?? [];
    return { ...all, [tile]: list.includes(id) ? list.filter((other) => other !== id) : [...list, id] };
  });
  return <section id={PICKER} className="home-picker" aria-labelledby="home-picker-title" data-component="HomeStart">
    <div><h2 id="home-picker-title">{t("home.pickTitle")}</h2><p>{t("home.pickNote")}</p></div>
    <div className="home-tiles" role="group" aria-labelledby="home-picker-title">
      {TILES.map((tile) => {
        const on = chosen.includes(tile);
        return <button key={tile} type="button" aria-pressed={on} data-tile={tile} onClick={() => toggle(tile)}>
          <span className="home-tile-picture"><TypePicture type={tile} />{on ? <span className="home-tile-check"><Lucide name="check" size={18} stroke={3} /></span> : null}</span>
          {tileLabel(tile)}
        </button>;
      })}
    </div>
    <div className="home-topic-rows">
      {open.map((tile) => <TopicRow key={tile} tile={tile} ids={near[tile]!} chosen={topics[tile] ?? []} onToggle={(id) => toggleTopic(tile, id)} />)}
    </div>
    <p className="sr-only" role="status">{open.length ? t("home.topicsOf", { name: tileLabel(open[open.length - 1]) }) : ""}</p>
    <div className="home-picker-foot">
      <button type="button" className="home-apply" disabled={!chosen.length} onClick={() => { setPicks(chosen, topics); window.scrollTo({ top: 0 }); }}>{t("home.pickApply")}</button>
      <button type="button" className="home-place" onClick={() => setWhere(true)}><Lucide name="map-pin" size={20} />{homeCityName()}</button>
    </div>
    <p>{t("home.pickPrivate")}</p>
    {where ? <PeopleWhere pull={null} onClose={() => setWhere(false)} /> : null}
  </section>;
}

const visitorLine = (person: Person) => {
  const mine = pickedInterests();
  const keys = interestKeysOf(person, false).sort((a, b) => Number(mine.has(b)) - Number(mine.has(a))).slice(0, 2);
  return keys.length ? formatList(keys.map(interestLabel), { type: "unit", style: "short" }) : person.homeCity ?? "";
};

export default function HomeStart({ plan, columns, now, more, onSignup, onStart }: {
  plan: VisitorPlan | null; columns: number; now: number; more: ReactNode; onSignup: () => void; onStart: () => void;
}) {
  const picks = homePicks.list;
  const city = homeCityName();
  const wide = columns > 1;
  const events = (ids: string[]) => ids.flatMap((id) => eventById(id) ?? []);
  const people = (plan?.people ?? []).flatMap((id) => demo.people.find((person) => person.id === id) ?? []);
  const spaces = (plan?.spaces ?? []).flatMap((id) => demo.spaces.find((space) => space.id === id) ?? []);
  const week = events(plan?.week ?? []), next = events(plan?.next_week ?? []);
  const nothing = !!plan && !week.length && !next.length && !people.length && !spaces.length;
  const weekSection = week.length ? <HomeSection icon="calendar" title={picks.length ? t("home.weekForYou") : t("home.weekIn", { city })} span={wide ? week.length : 1} columns={columns} rows={!wide}>
    {week.map((event) => wide ? <EventCard key={event.id} event={event} guest /> : <ItemRow key={event.id} item={event} line={eventLine(event, true)} />)}
  </HomeSection> : null;
  const spaceSection = spaces.length ? <HomeSection icon="map-pin" title={t(picks.length ? "home.placesForYou" : "home.openToEveryone")} span={wide ? spaces.length : 1} columns={columns} rows={!wide}>
    {spaces.map((space) => wide ? <SpaceCard key={space.id} space={space} now={now} /> : <ItemRow key={space.id} item={space} line={spaceLine(space, now)} />)}
  </HomeSection> : null;
  const peopleSection = people.length ? <HomeSection icon="users" title={picks.length ? t("home.theyLike", { interests: formatList(pickNames(picks).slice(0, 2).map((name) => name.toLocaleLowerCase())) }) : t("home.peopleIn", { city })} span={wide ? people.length : 1} columns={columns} pair>
    {people.map((person) => <PersonTile key={person.id} person={person} line={visitorLine(person)} />)}
  </HomeSection> : null;

  if (picks.length) return <>
    <header className="home-greeting"><h1><span>{t("home.forYouIn")}</span> {city}</h1></header>
    <div className="home-main">
      {nothing ? <p className="home-empty">{t("home.nothingFits")}</p> : null}
      <div className="home-grid">
        {weekSection}{spaceSection}
        <HomeSection icon="book-user" title={t("home.bringPeople")} span={1} columns={columns}>
          <ActionCard art={<PeopleArt />} title={t("home.bringPeople")} note={t("home.bringPeopleNote")} action={{ icon: "book-user", label: t("home.chooseApp"), run: bringPeople }} />
        </HomeSection>
        {peopleSection}
        {next.length ? <HomeSection icon="calendar" title={t("home.nextWeek")} span={1} columns={columns}>{next.map((event) => <EventCard key={event.id} event={event} guest />)}</HomeSection> : null}
      </div>
      {more}
    </div>
  </>;
  return <>
    <LandingHeader onSignup={onSignup} onStart={toPicker} />
    <InterestPicker near={plan?.topics} />
    <div className="home-main">
      <div className="home-grid">
        {weekSection}{peopleSection}{spaceSection}
        <HomeSection icon="shield-check" title={t("home.privateTitle")} span={1} columns={columns}>
          <ActionCard tone="private" icon="lock" title={t("home.privateHeading")} note={t("home.privateNote")} action={{ icon: "lock", label: t("home.privateMore"), run: openHowItWorks }} />
        </HomeSection>
      </div>
      <section className="home-try">
        <h2>{t("home.tryTitle")}</h2><p>{t("home.tryNote")}</p>
        <div><button type="button" className="primary" onClick={onStart}>{t("home.tryStart")}</button><button type="button" onClick={onSignup}>{t("onboarding.signUp")}</button></div>
      </section>
    </div>
  </>;
}
