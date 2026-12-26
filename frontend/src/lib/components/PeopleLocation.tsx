/**
 * "Shown around Berlin Mitte" at the very top of People (docs/specs/people-location.md), in the
 * style of the section captions. Tapping it, or pulling the list down past its top, reveals a map
 * with the area where people you've met see you, and lets you pick another city or area, use this
 * device's (coarse) location, or go back to your home city. A small hint teaches the pull the
 * first couple of times. Apple: PeopleLocationView.swift.
 */
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import { locationGranted, searchShownPlaces, type ShownPlaceOption } from "#lib/places";
import {
  autoCheck, backHome, chooseLocation, hintDone, homeCity, ownLocation, setAuto, shownPlace, shownPoint, shownRadius, takeHint,
  useDeviceLocation,
} from "#lib/own-location";
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";
import MapPreview from "./MapPreview";
import PeopleWhere, { WHERE_OPEN_PX } from "./PeopleWhere";
import "./PeopleLocation.css";

/** Pull distance (px) past the top that opens the panel. */
export const PULL_OPEN_PX = 72;

function scrollParent(node: HTMLElement | null): HTMLElement {
  for (let element = node?.parentElement; element; element = element.parentElement) {
    const { overflowY } = getComputedStyle(element);
    if ((overflowY === "auto" || overflowY === "scroll") && element.scrollHeight > element.clientHeight) return element;
  }
  return (document.scrollingElement as HTMLElement | null) ?? document.documentElement;
}

export default function PeopleLocation() {
  useStore();
  const [open, setOpen] = useState(false);
  const [hint] = useState(() => takeHint());
  const [pull, setPull] = useState(0);
  const [status, setStatus] = useState<"idle" | "detecting" | "failed">("idle");
  const [query, setQuery] = useState("");
  const [options, setOptions] = useState<ShownPlaceOption[]>([]);
  const line = useRef<HTMLDivElement>(null);
  const home = homeCity();
  const place = shownPlace() ?? home;
  const point = shownPoint();
  const current = ownLocation.current;

  // "Update when I travel": a quiet check when People opens (never a permission prompt).
  useEffect(() => {
    void autoCheck(locationGranted);
  }, []);

  function reveal(next: boolean) {
    setOpen(next);
    if (next) hintDone();
  }

  // Pull down past the top of the list (touch), or keep scrolling up at the top (wheel).
  // Before the first paint, so a pull right after opening isn't lost.
  useLayoutEffect(() => {
    const node = line.current;
    if (!node) return;
    // Events bubble to the window; the scrolling list is found when one arrives (it may only
    // overflow once its content is in).
    const target = window;
    let start: number | null = null;
    let distance = 0;
    // Refined: the list's own touch, watched from its start: a pull may begin further down and
    // reach the top on the way. `claimed`: the page keeps the touch, the browser doesn't scroll.
    let watched: { x: number; y: number } | null = null;
    let claimed = false;
    let wheel = 0;
    let wheelAt = 0;
    const atTop = () => scrollParent(node).scrollTop <= 0 && (document.scrollingElement?.scrollTop ?? 0) <= 0;
    const inList = (event: Event) => {
      const list = node.closest(".shell-stage");
      return !list || !(event.target instanceof Element) || list.contains(event.target) && !event.target.closest("#context-pane");
    };
    const touchStart = (event: Event) => {
      const touch = (event as TouchEvent).touches[0];
      if (REFINED) {
        const one = (event as TouchEvent).touches.length === 1 && touch && inList(event) && !document.querySelector("dialog[open]");
        watched = one ? { x: touch.clientX, y: touch.clientY } : null;
        start = null;
        distance = 0;
        claimed = false;
        setPull(0);
        return;
      }
      start = atTop() && touch && !document.querySelector("dialog[open]") ? touch.clientY : null;
      distance = 0;
    };
    const touchMove = (event: Event) => {
      const touch = (event as TouchEvent).touches[0];
      if (REFINED) {
        if (!watched || !touch) return;
        if (start === null) {
          const down = touch.clientY - watched.y;
          const across = Math.abs(touch.clientX - watched.x);
          const top = atTop();
          // At the top from the start: only a downward move is a pull. Otherwise it begins where the list arrives at its top.
          if (!top || down <= 0) { watched = { x: touch.clientX, y: touch.clientY }; return; }
          if (across > down) { watched = null; return; }
          start = watched.y;
        }
        // Safari decides at the first move whether it scrolls: left to it, it stretches the page
        // and reloads it (pull to refresh) instead of opening the map.
        if (event.cancelable) { event.preventDefault(); claimed = true; }
        distance = Math.max(0, touch.clientY - start);
        setPull(distance);
        return;
      }
      if (start === null || !touch) return;
      distance = Math.max(0, touch.clientY - start);
      setPull(Math.min(distance, PULL_OPEN_PX * 1.5));
    };
    const touchEnd = (event: Event) => {
      // Cancelled because the browser scrolls after all: the pull still counts. A pull the page had
      // to itself and that something else cut off (a call, an alert) doesn't.
      const cancelled = event.type === "touchcancel" && claimed;
      if (!cancelled && start !== null && distance >= (REFINED ? WHERE_OPEN_PX : PULL_OPEN_PX)) reveal(true);
      watched = null;
      start = null;
      distance = 0;
      setPull(0);
    };
    const onWheel = (event: Event) => {
      const { deltaY } = event as WheelEvent;
      if (!atTop() || deltaY >= 0 || document.querySelector("dialog[open]")) {
        wheel = 0;
        return;
      }
      const now = Date.now();
      wheel = now - wheelAt > 400 ? deltaY : wheel + deltaY;
      wheelAt = now;
      if (wheel <= -PULL_OPEN_PX * 3) {
        wheel = 0;
        reveal(true);
      }
    };
    target.addEventListener("touchstart", touchStart, { passive: true });
    target.addEventListener("touchmove", touchMove, { passive: !REFINED });
    target.addEventListener("touchend", touchEnd);
    if (REFINED) target.addEventListener("touchcancel", touchEnd);
    target.addEventListener("wheel", onWheel, { passive: true });
    return () => {
      target.removeEventListener("touchstart", touchStart);
      target.removeEventListener("touchmove", touchMove);
      target.removeEventListener("touchend", touchEnd);
      target.removeEventListener("touchcancel", touchEnd);
      target.removeEventListener("wheel", onWheel);
    };
  }, [REFINED || !!place]);

  useEffect(() => {
    const text = query.trim();
    if (text.length < 2) {
      setOptions([]);
      return;
    }
    const abort = new AbortController();
    const timer = setTimeout(() => {
      searchShownPlaces(text, abort.signal).then(setOptions).catch(() => !abort.signal.aborted && setOptions([]));
    }, 300);
    return () => {
      clearTimeout(timer);
      abort.abort();
    };
  }, [query]);

  async function detect() {
    setStatus("detecting");
    try {
      await useDeviceLocation();
      setStatus("idle");
    } catch {
      setStatus("failed");
    }
  }

  async function pick(option: ShownPlaceOption | string) {
    if (typeof option === "string") await chooseLocation(option);
    else await chooseLocation(option.city, option.area, option, option.country);
    setQuery("");
    setOptions([]);
  }

  if (REFINED) return (
    <div ref={line} className="people-location" data-component="PeopleLocation">
      <button type="button" className="people-location-pill" data-testid="people-location-line" aria-haspopup="dialog" aria-expanded={open} onClick={() => reveal(true)}>
        <Lucide name="map-pin" size={18} />
        {/* Without a home city there is nowhere to be shown yet; the map is where it is chosen. */}
        <span>{place ? t("people.shownAround", { place }) : t("people.locationCityPlaceholder")}</span>
        <Lucide name="chevron-down" size={18} />
      </button>
      {open || pull ? <PeopleWhere pull={open ? null : pull} onClose={() => setOpen(false)} /> : null}
    </div>
  );
  if (!place) return null;
  return (
    <div className="people-location" data-component="PeopleLocation" data-open={open || undefined}>
      <div ref={line} className="people-location-pull" style={{ height: pull ? `${pull}px` : undefined }} aria-hidden="true">
        {pull ? <span className="people-location-pull-text">{t("people.locationPullHint")}</span> : null}
      </div>
      <button
        type="button"
        className="people-location-line"
        data-testid="people-location-line"
        aria-expanded={open}
        onClick={() => reveal(!open)}
      >
        {t("people.shownAround", { place })}
        <svg width="12" height="12" viewBox="0 0 12 12" aria-hidden="true" className="people-location-chevron">
          <path d="M3 4.5 6 7.5 9 4.5" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      </button>
      {hint && !open ? <p className="people-location-hint" data-testid="people-location-hint">{t("people.locationPullHint")}</p> : null}
      {open ? (
        <section className="people-location-panel" data-testid="people-location-panel" aria-label={t("people.locationTitle")}>
          <h2 className="people-location-title">{t("people.locationTitle")}</h2>
          {point ? (
            <MapPreview latitude={point.latitude} longitude={point.longitude} zoom={current?.area ? 11 : 9} areaMetres={shownRadius()}
              label={place} description={t("people.locationArea", { place })} />
          ) : null}
          <p className="people-location-privacy">{t("people.locationPrivacy")}</p>
          <div className="people-location-actions">
            <button type="button" className="button secondary" data-testid="people-location-device" disabled={status === "detecting"} onClick={() => void detect()}>
              {status === "detecting" ? t("people.locationDetecting") : t("people.locationUseDevice")}
            </button>
            {current && home ? (
              <button type="button" className="button secondary" data-testid="people-location-home" onClick={() => void backHome()}>
                {t("people.locationBackHome", { city: home })}
              </button>
            ) : null}
          </div>
          {status === "failed" ? <p className="people-location-error" role="alert">{t("people.locationFailed")}</p> : null}
          <label className="people-location-search">
            <span>{t("people.locationChoose")}</span>
            <input
              type="search"
              data-testid="people-location-search"
              value={query}
              placeholder={t("people.locationCityPlaceholder")}
              onChange={(event) => setQuery(event.target.value)}
              onKeyDown={(event) => {
                if (event.key === "Enter" && query.trim()) {
                  event.preventDefault();
                  void pick(options[0] ?? query);
                }
              }}
            />
          </label>
          {options.length ? (
            <ul className="people-location-options" role="listbox">
              {options.map((option) => (
                <li key={`${option.city}|${option.area ?? ""}`}>
                  <button type="button" role="option" aria-selected={false} onClick={() => void pick(option)}>
                    {option.area ? t("people.placeWithArea", { city: option.city, area: option.area }) : option.city}
                    {option.country ? <span className="people-location-country">{option.country}</span> : null}
                  </button>
                </li>
              ))}
            </ul>
          ) : null}
          <label className="people-location-auto">
            <input type="checkbox" data-testid="people-location-auto" checked={ownLocation.auto} onChange={(event) => setAuto(event.target.checked)} />
            <span>
              {t("people.locationAuto")}
              <small>{t("people.locationAutoHint")}</small>
            </span>
          </label>
          <p className="people-location-home-line">
            {home ? t("people.locationHome", { city: home }) : t("people.locationNoHome")}{" "}
            <a href={sectionHref("profile")} onClick={(event) => { event.preventDefault(); void goto(sectionHref("profile")); }}>
              {home ? t("people.locationChangeHome") : t("people.locationSetHome")}
            </a>
          </p>
          <button type="button" className="button" data-testid="people-location-done" onClick={() => setOpen(false)}>{t("people.locationDone")}</button>
        </section>
      ) : null}
    </div>
  );
}
