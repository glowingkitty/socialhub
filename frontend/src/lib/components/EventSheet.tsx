import { useId, useState } from "react";
import { createPortal } from "react-dom";
import { backend } from "#lib/backend";
import { demo, notify } from "#lib/demo";
import { postMedia } from "#lib/demo-post-store";
import { spaceChoices } from "#lib/event-space";
import { EVENT_AUDIENCES, MAX_QUESTION, MAX_QUESTIONS, itemError, questionId } from "#lib/gatherings";
import { t, tRich } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { circleContext } from "#lib/circles";
import { useItemPicture } from "#lib/item-picture";
import { avatarSrc } from "#lib/media";
import { SIMILAR_DISMISS, SIMILAR_HEADING, SIMILAR_HINT, showSimilar } from "#lib/similar-events";
import { distanceOf } from "#lib/space-facts";
import { pictureType, typePictureColour } from "#lib/type-pictures";
import type { EventItem, Post, SpaceItem } from "#lib/types";
import { useEffect } from "react";
import { MainButton } from "./ActionRow";
import { isAudienceKind } from "./AudienceIcon";
import { ReachIcon } from "./PostBox";
import BottomSheet from "./BottomSheet";
import type { EventForm, EventFormPage } from "./EventComposer";
import { MonthCalendar, SheetIcon, SheetRow, SheetToggle } from "./FormSheet";
import ItemMediaField from "./ItemMediaField";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import SpaceComposer from "./SpaceComposer";
import TagEditor from "./TagEditor";
import TypePicture from "./TypePicture";
import type { ItemMedia } from "#lib/backend/types";

const URL_PLACEHOLDER = "https://"; // i18n-ignore: URL scheme

/** The chosen cover (its thumbnail on this device), else nothing. */
function useCover(media: ItemMedia[], itemId?: string) {
  const [src, setSrc] = useState<string>();
  const first = media[0];
  useEffect(() => {
    if (!first) return setSrc(undefined);
    if ("keep" in first) return setSrc(itemId ? postMedia({ id: itemId } as Post)[first.keep]?.feed : undefined);
    const url = URL.createObjectURL(first.thumbnail);
    setSrc(url);
    return () => URL.revokeObjectURL(url);
  }, [first, itemId]);
  return src;
}

function ItemThumb({ item }: { item: SpaceItem | EventItem }) {
  const picture = useItemPicture(item);
  return picture.src ? <img src={picture.src} alt="" onError={picture.onError} /> : <TypePicture type={picture.type} />;
}

/** Create or edit an event in the refined design (docs/ui/refined, `PhEvNew`, `PhEvWhen`, `PhEvWhere`, `PhEvSign`): the same form, one sheet with pages. */
export default function EventSheet({ form, onClose, preview }: { form: EventForm; onClose: () => void; preview?: boolean }) {
  const id = useId();
  const { page, setPage, event, editing, compact } = form;
  const [month, setMonth] = useState(form.startDate.slice(0, 7));
  const [range, setRange] = useState(form.endDate !== form.startDate);
  const [query, setQuery] = useState("");
  const [adding, setAdding] = useState(false);
  const [guidelines, setGuidelines] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const cover = useCover(form.media, event?.id);
  const type = pictureType({ category: event?.category, interests: form.tags.tags });
  const create = backend().spaces?.create;
  const connections = form.connections;
  const main = page === "main";
  const day = (date: string) => date ? formatDate(new Date(`${date}T12:00`), { weekday: "short", day: "numeric", month: "short" }) : "";

  /** Ending before it starts on the same day means after midnight. */
  function done() {
    if (page === "when" && form.startDate === form.endDate && form.endTime <= form.startTime) {
      const next = new Date(`${form.startDate}T12:00`);
      next.setDate(next.getDate() + 1);
      form.setEndDate(`${next.getFullYear()}-${String(next.getMonth() + 1).padStart(2, "0")}-${String(next.getDate()).padStart(2, "0")}`);
    }
    form.setError("");
    setPage("main");
  }
  function pick(date: string) {
    if (range && date > form.startDate && form.endDate === form.startDate) return form.setEndDate(date);
    form.setStartDate(date);
    form.setEndDate(date);
  }

  const titles: Record<EventFormPage, string> = {
    main: t(editing ? "events.editEvent" : "events.newEvent"), when: t("events.when"), where: t("events.where"), signup: t("events.signupPage"),
    tags: t("interests.tags"), ticket: t("events.ticketAndLink"), invite: t("events.invite"),
  };
  const picture = <>
    {cover ? <img src={cover} alt="" /> : <TypePicture type={type} />}
    {!compact ? <div className="sheet-cover" hidden={!main}>
      <ItemMediaField max={1} value={form.media} onChange={form.setMedia} itemId={event?.id} label={t("events.addCoverShort")} disabled={form.saving} preview={preview} onBusy={form.setBusy} />
    </div> : null}
  </>;
  const [, audienceLabel, audienceHint] = EVENT_AUDIENCES.find(([value]) => value === form.audience)!;

  return <BottomSheet className="form-sheet" heading={titles[page]} picture={picture} tint={typePictureColour(type)} data-component="EventComposer" data-page={page}
    closeLabel={main ? undefined : t("common.back")} closeDisabled={form.saving} onClose={() => main ? onClose() : done()}
    footer={main ? <>
      {editing && event?.own ? <RoundButton icon="trash-2" label={t("events.deleteEvent")} tone="surface" size={56} iconSize={26} disabled={form.saving} onClick={() => setConfirming(true)} /> : null}
      <MainButton type="submit" form={id} icon="check" name={form.saving ? undefined : t(editing ? "events.saveChanges" : "events.createEvent")} label={form.saving ? t("events.saving") : t(editing ? "common.save" : "events.create")} disabled={form.saving || form.busy || !form.title.trim()} />
    </> : <MainButton icon="check" label={t("common.save")} onClick={done} />}>
    <form id={id} className="form-sheet-page" onSubmit={form.submit} aria-label={t(editing ? "events.editEvent" : "events.createEvent")} noValidate hidden={!main}>
      {form.note ? <p className="sheet-hint" role="note" data-testid="event-prefill-note">{form.note}</p> : null}
      {confirming ? <div className="sheet-error" role="alertdialog" aria-label={t("events.deleteConfirmTitle")}>
        <p>{t("events.deleteConfirmBody")}</p>
        <div className="sheet-pair">
          <button type="button" autoFocus onClick={() => setConfirming(false)}>{t("events.keepIt")}</button>
          <button type="button" onClick={() => {
            setConfirming(false);
            void backend().events!.remove(event!.id).then(() => { notify(t("events.eventDeleted")); onClose(); }).catch((failure) => form.setError(itemError(failure)));
          }}><Lucide name="trash-2" size={20} />{t("common.delete")}</button>
        </div>
      </div> : null}
      <input className="sheet-field title" required maxLength={200} aria-label={t("events.fieldName")} placeholder={t("events.fieldName")} value={form.title} onChange={(e) => form.setTitle(e.currentTarget.value)} />
      {form.similar.length ? <section ref={showSimilar} tabIndex={-1} className="sheet-similar" aria-label={t(SIMILAR_HEADING)} data-testid="event-similar">
        <strong>{t(SIMILAR_HEADING)}</strong><p className="sheet-hint">{t(SIMILAR_HINT)}</p>
        <ul className="sheet-rows">{form.similar.map((item) => <li key={item.id}><SheetRow picture={<ItemThumb item={item} />} title={item.title} label={t("events.openTitle", { title: item.title })}
          note={[item.date, item.time, item.body?.online ? t("events.online") : [...new Set([item.venue, item.address].filter(Boolean))].join(", ")].filter(Boolean).join(" · ")} end="chevron-right" onClick={() => form.openExisting(item)} /></li>)}</ul>
        <button type="submit" className="sheet-add" disabled={form.saving || form.busy}><Lucide name="check" size={20} />{t(SIMILAR_DISMISS)}</button>
      </section> : null}
      <textarea className="sheet-field" maxLength={4000} rows={2} aria-label={t("events.fieldDescription")} placeholder={t("events.whatHappens")} value={form.text} onChange={(e) => form.setText(e.currentTarget.value)} />
      <div className="sheet-pair">
        <button type="button" aria-label={t("events.whenDate", { date: day(form.startDate) })} onClick={() => setPage("when")}><Lucide name="calendar" size={20} />{day(form.startDate)}</button>
        <button type="button" aria-label={t("events.whenTime", { start: form.startTime, end: form.endTime })} onClick={() => setPage("when")}><Lucide name="clock" size={20} />{form.startTime} – {form.endTime}</button>
      </div>
      {form.online ? <SheetRow icon="video" title={t("events.online")} note={form.onlineUrl || t("events.onlineLink")} onClick={() => setPage("where")} />
        : form.space ? <SheetRow picture={<ItemThumb item={form.space} />} title={form.space.title} note={form.space.address} onClick={() => setPage("where")} />
        : <SheetRow icon="map-pin" title={t("events.where")} note={t("events.chooseSpace")} onClick={() => setPage("where")} />}
      <div className="sheet-icons">
        {!compact ? <>
          <SheetIcon icon="tag" label={t("interests.tags")} count={form.tags.tags.length} onClick={() => setPage("tags")} />
          <SheetIcon icon="ticket" label={titles.ticket} on={form.ticket || form.external || !!form.parent} onClick={() => setPage("ticket")} />
          <SheetIcon icon="clipboard-list" label={titles.signup} on={form.approval || !!form.questions.length || form.audience === "public" && form.who === "plus"} onClick={() => setPage("signup")} />
          {!editing || form.audience === "invited" ? <SheetIcon icon="user-plus" label={titles.invite} on={form.audience === "invited"} count={form.audience === "invited" ? form.invitees.length : 0} onClick={() => setPage("invite")} /> : null}
        </> : null}
        <div className="sheet-audience" role="radiogroup" aria-label={t("events.whoCanSee")}>
          {(["close", "met", "public"] as const).map((value) => {
            const [, label, hint] = EVENT_AUDIENCES.find(([known]) => known === value)!;
            return <label key={value} title={t(label)}><ReachIcon value={value} size={value === "met" ? 22 : 20} />
              <input type="radio" name={`${id}-audience`} value={value} aria-label={t(label)} aria-description={t(hint)} checked={form.audience === value} disabled={editing && form.audience !== value}
                onChange={() => { form.setAudience(value); form.setInvitees([]); }} /></label>;
          })}
        </div>
      </div>
      <p className="sheet-hint">{isAudienceKind(form.audience) || form.audience === "invited" ? <><strong>{t(audienceLabel)}</strong> · {t(audienceHint)}{" "}</> : null}
        {editing ? t("events.audienceFixed") : form.audience === "public" ? tRich("events.publicChecked", { link: (chunks) => <a href="/legal/guidelines" onClick={(e) => { e.preventDefault(); setGuidelines(true); }}>{chunks}</a> }) : t("events.privateEncrypted")}</p>
      {compact ? <p className="sheet-hint">{form.externalUrl}</p> : null}
      {form.status ? <p className="sheet-hint" role="status">{form.status}</p> : null}
    </form>

    {page === "when" ? <div className="form-sheet-page">
      <MonthCalendar month={month} onMonth={setMonth} from={form.startDate} to={form.endDate} onPick={pick} />
      <div className="sheet-times">
        <input className="sheet-time" type="time" required aria-label={t("events.startTime")} value={form.startTime} onChange={(e) => form.setStartTime(e.currentTarget.value)} />
        <Lucide name="arrow-right" size={22} />
        <input className="sheet-time" type="time" required aria-label={t("events.endTime")} value={form.endTime} onChange={(e) => form.setEndTime(e.currentTarget.value)} />
      </div>
      <div className="sheet-group"><SheetToggle icon="calendar-days" checked={range} note={range && form.endDate !== form.startDate ? `${day(form.startDate)} – ${day(form.endDate)}` : undefined}
        onChange={(on) => { setRange(on); if (!on) form.setEndDate(form.startDate); }}>{t("events.severalDays")}</SheetToggle></div>
      <p className="sheet-hint">{t("events.timesAreIn", { zone: form.zone.replace(/_/g, " ") })}</p>
    </div> : null}

    {page === "where" ? <div className="form-sheet-page" data-testid="event-space-picker">
      <label className="sheet-search"><Lucide name="search" size={20} />
        <input type="search" maxLength={120} autoComplete="off" aria-label={t("events.spaceSearch")} placeholder={t("events.spaceSearchShort")} value={query} onChange={(e) => setQuery(e.currentTarget.value)} /></label>
      <div className="sheet-rows">
        {[...new Map([...(form.space && !query.trim() ? [form.space] : []), ...spaceChoices(demo.spaces, query, circleContext(demo.me).city)].map((space) => [space.id, space])).values()].slice(0, 6)
          .map((space) => <SheetRow key={space.id} picture={<ItemThumb item={space} />} title={space.title} note={[distanceOf(space), space.address].filter(Boolean).join(" · ")} end={null}
            selected={!form.online && form.space?.id === space.id} onClick={() => { form.setOnline(false); form.setSpace(space); form.setError(""); }} />)}
        <SheetRow icon="plus" title={t("events.spaceAdd")} end={null} disabled={!create} onClick={() => setAdding(true)} />
        <SheetRow icon="video" title={t("events.online")} end={null} selected={form.online} onClick={() => form.setOnline(true)} />
      </div>
      {form.online ? <>
        <p className="sheet-hint" role="note">{t("events.onlineNudge")}</p>
        <input className="sheet-field" type="url" inputMode="url" aria-label={t("events.onlineLink")} placeholder={URL_PLACEHOLDER} value={form.onlineUrl} onChange={(e) => form.setOnlineUrl(e.currentTarget.value)} />
      </> : null}
    </div> : null}

    {page === "signup" ? <div className="form-sheet-page" data-testid="signup-settings">
      {form.audience === "public" ? <div className="sheet-rows sheet-who" role="group" aria-labelledby={`${id}-who`}>
        <strong id={`${id}-who`} className="sheet-label">{t("events.whoCanJoin")}</strong>
        <SheetRow icon="users" title={t("events.joinEveryone")} note={t("events.joinEveryoneNote")} end={null} selected={form.who === "everyone"} onClick={() => form.setWho("everyone")} />
        <SheetRow icon="sparkles" title={t("events.joinPlus")} note={t("events.joinPlusNote")} end={null} selected={form.who === "plus"} onClick={() => form.setWho("plus")} />
      </div> : null}
      <div className="sheet-group">
        <SheetToggle icon="user-check" checked={form.approval} onChange={form.setApproval}>{t("events.confirmEveryone")}</SheetToggle>
        {!form.online && form.audience === "public" ? <SheetToggle icon="map-pin" checked={form.addressFor === "attendees"} onChange={(on) => form.setAddressFor(on ? "attendees" : "everyone")}>{t("events.addressAfterSignup")}</SheetToggle> : null}
      </div>
      <div className="sheet-rows">
        {form.questions.map((question, index) => <div key={question.id} className="sheet-question" role="group" aria-label={t("events.questionNumber", { number: index + 1 })}>
          <Lucide name="circle-help" size={20} />
          <input type="text" aria-label={t("events.questionNumber", { number: index + 1 })} maxLength={MAX_QUESTION} value={question.text} placeholder={t("events.questionPlaceholder")}
            onChange={(e) => { const text = e.currentTarget.value; form.setQuestions((list) => list.map((entry) => entry.id === question.id ? { ...entry, text } : entry)); }} />
          <label><input type="checkbox" checked={question.required} onChange={(e) => { const required = e.currentTarget.checked; form.setQuestions((list) => list.map((entry) => entry.id === question.id ? { ...entry, required } : entry)); }} />{t("events.required")}</label>
          <button type="button" aria-label={t("events.removeQuestion", { number: index + 1 })} onClick={() => form.setQuestions((list) => list.filter((entry) => entry.id !== question.id))}><Lucide name="x" size={18} /></button>
        </div>)}
        {form.questions.length < MAX_QUESTIONS ? <button type="button" className="sheet-add" onClick={() => form.setQuestions((list) => [...list, { id: questionId(list), text: "", required: true }])}><Lucide name="plus" size={20} />{t("events.askQuestion")}</button> : null}
      </div>
      {form.questions.length ? <p className="sheet-hint">{t("events.questionsHint")}</p> : null}
      {!form.online && form.audience !== "public" ? <p className="sheet-hint">{t("events.addressPrivateHint")}</p> : null}
    </div> : null}

    {page === "ticket" ? <div className="form-sheet-page">
      <div className="sheet-group">
        <SheetToggle icon="ticket" checked={form.ticket} onChange={form.setTicket}>{t("events.ticketRequiredCheck")}</SheetToggle>
        <SheetToggle icon="external-link" checked={form.external} onChange={form.setExternal}>{t("events.externalCheck")}</SheetToggle>
      </div>
      {form.external ? <>
        <input className="sheet-field" type="url" inputMode="url" aria-label={t("events.externalPageLink")} placeholder={URL_PLACEHOLDER} value={form.externalUrl} onChange={(e) => form.setExternalUrl(e.currentTarget.value)} />
        <p className="sheet-hint">{t("events.externalHint")}</p>
      </> : null}
      {form.parentEvents.length || form.parent ? <select className="sheet-add" aria-label={t("events.parentPicker")} value={form.parent} onChange={(e) => form.setParent(e.currentTarget.value)}>
        <option value="">{t("events.standalone")}</option>
        {form.parent && !form.parentEvents.some((item) => item.id === form.parent) ? <option value={form.parent}>{t("events.currentConference")}</option> : null}
        {form.parentEvents.map((item) => <option value={item.id} key={item.id}>{item.title}</option>)}
      </select> : null}
    </div> : null}

    {page === "tags" ? <div className="form-sheet-page"><TagEditor {...form.tags} gathering /></div> : null}

    {page === "invite" ? <div className="form-sheet-page">
      <div className="sheet-rows" role="group" aria-label={t("events.invite")}>
        {connections.map((person) => <SheetRow key={person.id} picture={<img src={avatarSrc(person)} alt="" />} title={person.name} end={null} selected={form.invitees.includes(person.id)} onClick={() => {
          const list = form.invitees.includes(person.id) ? form.invitees.filter((entry) => entry !== person.id) : [...form.invitees, person.id];
          form.setInvitees(list);
          // Taking the last person out never makes the event public: another choice of who sees it does.
          if (!editing) form.setAudience("invited");
        }} />)}
      </div>
      <p className="sheet-hint">{t(connections.length ? "events.audienceInvitedHint" : "events.connectFirst")}</p>
    </div> : null}
    {form.error ? <p className="sheet-error" role="alert">{form.error}</p> : null}
    {adding && create ? createPortal(<SpaceComposer requirePoint onClose={() => setAdding(false)} onSave={async (draft) => { form.setOnline(false); form.setSpace(await create(draft)); }} />, document.body) : null}
    {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
  </BottomSheet>;
}
