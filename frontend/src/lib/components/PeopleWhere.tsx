/**
 * "Where are you" of the refined design (docs/ui/refined, `R2WhereB`, `R2Pull`): the whole map with
 * the area where people you've met see you, and one card to change it. It opens from the pill at the
 * top of People, or comes down with the finger when the list is pulled past its top.
 *
 * Everything chosen here is a draft: nothing changes or is shared before "Show me here". Only
 * "Update when I travel" applies at once, as a preference of this device.
 */
import { useEffect, useId, useLayoutEffect, useRef, useState, type PointerEvent } from "react";
import { createPortal } from "react-dom";
import { t } from "#lib/i18n";
import { reducedMotion } from "#lib/motion";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import { searchShownPlaces, type ShownPlaceOption } from "#lib/places";
import {
  backHome, chooseLocation, detectLocation, homeCity, ownLocation, setAuto, showDetected, shownPlace, shownPoint, shownRadius,
  type ShownLocation,
} from "#lib/own-location";
import Lucide from "./Lucide";
import MapPreview from "./MapPreview";
import RoundButton from "./RoundButton";
import { MainButton } from "./ActionRow";
import "./PeopleWhere.css";

/** The page follows the finger this much faster, so a short pull shows enough of the map. */
const FOLLOW = 1.4;
/** Pull distance (px) that opens the map when let go. */
export const WHERE_OPEN_PX = 136;
const SLIDE_MS = 420;
/** Nowhere chosen yet and no home city: central Europe from far away, without a circle. */
const NOWHERE = { latitude: 50.5, longitude: 10.5, zoom: 5 };

type Draft = { by: "current" | "home" } | { by: "device"; found: ShownLocation | null } | { by: "manual"; option: ShownPlaceOption };

interface Props {
  /** Pixels pulled so far while the finger is down; null once it is let go or for a tap. */
  pull: number | null;
  onClose: () => void;
}

const place = (option: ShownPlaceOption) => option.area ? t("people.placeWithArea", { city: option.city, area: option.area }) : option.city;

export default function PeopleWhere({ pull, onClose }: Props) {
  const dialog = useRef<HTMLDialogElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const ids = useId();
  const [draft, setDraft] = useState<Draft>({ by: "current" });
  const [status, setStatus] = useState<"idle" | "detecting" | "failed" | "saving">("idle");
  const [query, setQuery] = useState("");
  const [searching, setSearching] = useState(false);
  const [options, setOptions] = useState<ShownPlaceOption[]>([]);
  const [wide, setWide] = useState(() => matchMedia("(min-width: 700px)").matches);
  const closing = useRef(false);
  const alive = useRef(true);
  const swipe = useRef<{ id: number; y: number } | null>(null);
  const open = pull === null;

  /** Move the page and the map together: `y` is how much of the map shows. */
  function slide(y: number, moving: boolean) {
    const root = document.documentElement;
    const height = window.innerHeight;
    root.dataset.where = moving ? "moving" : "pulling";
    root.style.setProperty("--where-y", `${Math.min(y, height)}px`);
    root.style.setProperty("--where-p", String(Math.min(1, Math.max(0, y / height))));
  }
  function modal() {
    const node = dialog.current;
    if (!node || node.matches(":modal")) return;
    if (node.open) node.close();
    node.showModal();
    node.focus({ preventScroll: true });
  }

  useLayoutEffect(() => {
    alive.current = true;
    slide(0, false);
    if (!open) dialog.current?.show();
    const media = matchMedia("(min-width: 700px)");
    const update = () => setWide(media.matches);
    media.addEventListener("change", update);
    return () => {
      alive.current = false;
      media.removeEventListener("change", update);
      const root = document.documentElement;
      delete root.dataset.where;
      root.style.removeProperty("--where-y");
      root.style.removeProperty("--where-p");
    };
  }, []);
  useLayoutEffect(() => {
    if (!open) return slide(pull * FOLLOW, false);
    modal();
    // The start must be drawn once, or there is nothing to move from.
    void dialog.current?.offsetHeight;
    slide(window.innerHeight, !reducedMotion());
    const resized = () => { if (!closing.current) slide(window.innerHeight, false); };
    addEventListener("resize", resized);
    return () => removeEventListener("resize", resized);
  }, [pull]);

  function close() {
    if (closing.current) return;
    closing.current = true;
    if (reducedMotion()) return onClose();
    slide(0, true);
    setTimeout(() => { if (alive.current) onClose(); }, SLIDE_MS);
  }

  useEffect(() => {
    const text = query.trim();
    if (text.length < 2) return setOptions([]);
    const abort = new AbortController();
    const timer = setTimeout(() => {
      searchShownPlaces(text, abort.signal).then(setOptions).catch(() => !abort.signal.aborted && setOptions([]));
    }, 300);
    return () => { clearTimeout(timer); abort.abort(); };
  }, [query]);

  const home = homeCity();
  const current = ownLocation.current;
  const shown: ShownLocation | null = draft.by === "home" ? null
    : draft.by === "device" ? draft.found
    : draft.by === "manual" ? { city: draft.option.city, area: draft.option.area, country: draft.option.country, source: "manual", at: 0, point: draft.option }
    : current;
  const name = shownPlace(shown) ?? "";
  const point = shownPoint(shown);
  const zoom = (shown?.area ? 12 : 10) + Number(wide);

  function choose(option: ShownPlaceOption) {
    setDraft({ by: "manual", option });
    setStatus("idle");
    setQuery("");
    setOptions([]);
    setSearching(false);
    field.current?.blur();
  }
  async function detect() {
    setStatus("detecting");
    try {
      const found = await detectLocation();
      if (!alive.current) return;
      setDraft({ by: "device", found });
      setStatus("idle");
    } catch {
      if (alive.current) setStatus("failed");
    }
  }
  async function confirm() {
    setStatus("saving");
    try {
      if (draft.by === "home") await backHome();
      else if (draft.by === "device") await showDetected(draft.found);
      else if (draft.by === "manual") await chooseLocation(draft.option.city, draft.option.area, draft.option, draft.option.country);
    } finally {
      if (alive.current) { setStatus("idle"); close(); }
    }
  }

  // The map goes back up with a swipe, as it came down.
  function release(event: PointerEvent) {
    const from = swipe.current;
    swipe.current = null;
    if (!from || from.id !== event.pointerId) return;
    if (from.y - event.clientY > WHERE_OPEN_PX) close();
    else slide(window.innerHeight, !reducedMotion());
  }

  // Outside the page, which moves down while the map comes.
  return createPortal(
    <dialog ref={dialog} className="people-where" tabIndex={-1} aria-labelledby={`${ids}-title`} data-testid="people-location-panel" data-component="PeopleWhere"
      onCancel={(event) => {
        event.preventDefault();
        if (searching) { setSearching(false); setQuery(""); dialog.current?.focus({ preventScroll: true }); }
        else close();
      }}>
      <div className="where-screen">
        <div className="where-map" data-nowhere={!point || undefined}
          onPointerDown={(event) => { swipe.current = { id: event.pointerId, y: event.clientY }; setSearching(false); event.currentTarget.setPointerCapture(event.pointerId); }}
          onPointerMove={(event) => { if (swipe.current?.id === event.pointerId && !closing.current) slide(window.innerHeight - Math.max(0, swipe.current.y - event.clientY), false); }}
          onPointerUp={release} onPointerCancel={release}>
          {point ? <MapPreview latitude={point.latitude} longitude={point.longitude} zoom={zoom} areaMetres={shownRadius(shown)}
            description={t("people.locationArea", { place: name })} />
            : <MapPreview latitude={NOWHERE.latitude} longitude={NOWHERE.longitude} zoom={NOWHERE.zoom} areaMetres={1} description={t("people.locationTitle")} />}
          {point ? <span className="where-here" aria-hidden="true"><Lucide name="map-pin" size={wide ? 24 : 20} /><span>{name}</span></span> : null}
        </div>
        <div className="where-top">
          <RoundButton icon="x" label={t("common.close")} tone="surface" size={52} iconSize={24} data-testid="people-location-done" onClick={close} />
          <div className="where-search" onBlur={(event) => { if (!event.currentTarget.contains(event.relatedTarget)) setSearching(false); }}>
            <label className="where-field">
              <Lucide name="search" size={20} />
              <span className="sr-only">{t("people.locationChoose")}</span>
              <input ref={field} type="search" value={query} placeholder={t("people.locationCityPlaceholder")} autoComplete="off" enterKeyHint="search"
                data-testid="people-location-search" onFocus={() => setSearching(true)}
                onChange={(event) => { setQuery(event.target.value); setSearching(true); }}
                onKeyDown={(event) => {
                  if (event.key !== "Enter" || !query.trim()) return;
                  event.preventDefault();
                  choose(options[0] ?? { city: query.trim() } as ShownPlaceOption);
                }} />
            </label>
            {searching && options.length ? (
              <ul className="where-panel where-options">
                {options.map((option) => (
                  <li key={`${option.city}|${option.area ?? ""}`}>
                    <button type="button" onClick={() => choose(option)}>
                      <span>{place(option)}</span>
                      {option.country ? <small>{option.country}</small> : null}
                    </button>
                  </li>
                ))}
              </ul>
            ) : searching && !query.trim() ? (
              <div className="where-panel where-about">
                <p>{t("people.locationPrivacy")}</p>
                <p>
                  {home ? t("people.locationHome", { city: home }) : t("people.locationNoHome")}{" "}
                  <a href={sectionHref("profile")} onClick={(event) => { event.preventDefault(); void goto(sectionHref("profile")); }}>
                    {home ? t("people.locationChangeHome") : t("people.locationSetHome")}
                  </a>
                </p>
              </div>
            ) : null}
          </div>
          <RoundButton icon="navigation" className="where-locate" label={status === "detecting" ? t("people.locationDetecting") : t("people.locationUseDevice")}
            tone="surface" size={wide ? 52 : 56} iconSize={wide ? 24 : 26} aria-busy={status === "detecting" || undefined} disabled={status === "detecting"}
            data-testid="people-location-device" onClick={() => void detect()} />
        </div>
        <section className="where-card" aria-labelledby={`${ids}-title`}>
          <h2 id={`${ids}-title`}>{name ? <><small>{t("people.locationSeenIn")}</small> <span>{name}</span></> : <span>{t("people.locationTitle")}</span>}</h2>
          {status === "failed" ? <p className="where-note" role="alert">{t("people.locationFailed")}</p>
            : status === "detecting" ? <p className="where-note" role="status">{t("people.locationDetecting")}</p> : null}
          {home || current ? <div className="where-cities">
            {home ? <button type="button" aria-pressed={!shown} title={home} data-testid="people-location-home" onClick={() => { setDraft({ by: "home" }); setStatus("idle"); }}>
              <Lucide name="house" size={18} />{t("people.locationHomeShort")}
            </button> : null}
            {current ? <button type="button" aria-pressed={!!shown && shownPlace(shown) === shownPlace(current)} onClick={() => { setDraft({ by: "current" }); setStatus("idle"); }}>
              <Lucide name="history" size={18} />{shownPlace(current)}
            </button> : null}
          </div> : null}
          <label className="where-auto" title={t("people.locationAutoHint")}>
            <span className="where-auto-icon"><Lucide name="plane" size={21} /></span>
            <span className="where-auto-text">{t("people.locationAuto")}<span className="sr-only">. {t("people.locationAutoHint")}</span></span>
            <input type="checkbox" role="switch" data-testid="people-location-auto" checked={ownLocation.auto} onChange={(event) => setAuto(event.target.checked)} />
          </label>
          <MainButton icon="check" label={t("people.locationShowHere")} disabled={!name || status === "saving" || status === "detecting"} data-testid="people-location-confirm" onClick={() => void confirm()} />
        </section>
      </div>
    </dialog>,
    document.body,
  );
}
