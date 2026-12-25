import { useLayoutEffect, useRef, useState, type CSSProperties, type KeyboardEvent, type MouseEvent, type PointerEvent, type ReactNode } from "react";
import { REFINED } from "#lib/refined";
import { reducedMotion } from "#lib/motion";
import "./ProfileSections.css";

interface Props {
  tabs: string[];
  selected: string;
  fitTabs?: boolean;
  label: string;
  title: (tab: string) => string;
  /** The refined design's icon above each title. */
  icon?: (tab: string) => ReactNode;
  select: (tab: string) => void;
  children: (tab: string, active: boolean) => ReactNode;
}

type Surface = "bar" | "content";
interface Drag {
  id: number;
  surface: Surface;
  x: number;
  y: number;
  start: number;
  centre: number;
  time: number;
  width: number;
  height: number;
  horizontal: boolean;
}

const snapDuration = 300;
const closest = (centres: number[], x: number) => {
  const end = centres.findIndex((centre) => centre >= x);
  if (end === -1) return centres.length - 1;
  if (end === 0) return 0;
  return end - (centres[end] - x) / (centres[end] - centres[end - 1]);
};

/** The refined design keeps the open section centred and moves its colour with the swipe. */
const labelSpace = 48;
function sweep(index: number, page: number) {
  const offset = page - index;
  if (Math.abs(offset) >= 1) return "linear-gradient(var(--ink), var(--ink))";
  if (offset === 0) return "linear-gradient(var(--accent), var(--accent))";
  const at = Math.round((offset > 0 ? offset : 1 + offset) * 100);
  const [from, to] = offset > 0 ? ["var(--ink)", "var(--accent)"] : ["var(--accent)", "var(--ink)"];
  return `linear-gradient(to right, ${from} ${at - 6}%, ${to} ${at + 6}%)`;
}

export default function ProfileSections({ tabs, selected, fitTabs: fit, title, icon, label, select, children }: Props) {
  const fitTabs = fit && !REFINED;
  const bar = useRef<HTMLDivElement>(null);
  const track = useRef<HTMLDivElement>(null);
  const pager = useRef<HTMLDivElement>(null);
  const drag = useRef<Drag | null>(null);
  const position = useRef<number | null>(null);
  const measured = useRef(false);
  const suppressClick = useRef(false);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const [barFits, setBarFits] = useState(false);
  const [barSize, setBarSize] = useState({ visible: 0, labels: 0 });
  const [centres, setCentres] = useState<number[]>([]);
  const [widths, setWidths] = useState<number[]>([]);
  const [motion, setMotion] = useState<{ page: number; from: number; height: number; dragging: boolean } | null>(null);
  const active = Math.max(0, tabs.indexOf(selected));
  const page = motion?.page ?? active;
  const left = Math.floor(page);
  const right = Math.ceil(page);
  const centre = (centres[left] ?? 0) + ((centres[right] ?? 0) - (centres[left] ?? 0)) * (page - left);
  // The line is as long as the open title and stretches a little on its way to the next one.
  const line = (widths[left] ?? 0) + ((widths[right] ?? 0) - (widths[left] ?? 0)) * (page - left) + Math.sin(Math.PI * (page - left)) * 40;
  const alignEnds = !!fitTabs && !barFits && barSize.visible > 0;
  const minScroll = barSize.visible / 2 - 16;
  const maxScroll = Math.max(minScroll, barSize.labels - barSize.visible / 2 + 16);
  const scroll = alignEnds ? Math.max(minScroll, Math.min(maxScroll, centre)) : centre;

  useLayoutEffect(() => {
    const node = track.current;
    const strip = bar.current;
    if (!node || !strip) return;
    const measure = () => {
      const buttons = [...node.querySelectorAll<HTMLElement>("[role=tab]")];
      setCentres(buttons.map(button => button.offsetLeft + button.offsetWidth / 2));
      setWidths(buttons.map(button => Math.max(0, button.offsetWidth - labelSpace)));
      const gap = Number.parseFloat(getComputedStyle(node).columnGap) || 0;
      const total = buttons.reduce((width, button) => width + button.offsetWidth, 0) +
        gap * Math.max(0, buttons.length - 1);
      setBarSize({ visible: strip.clientWidth, labels: total });
      setBarFits(!!fitTabs && total <= strip.clientWidth);
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(strip);
    for (const button of node.querySelectorAll("[role=tab]")) observer.observe(button);
    return () => observer.disconnect();
  }, [fitTabs, tabs.join("|")]);

  useLayoutEffect(() => {
    const strip = bar.current;
    if (!strip) return;
    if (barFits) {
      strip.scrollLeft = 0;
      return;
    }
    if (!measured.current || motion?.dragging || matchMedia("(prefers-reduced-motion: reduce)").matches) {
      strip.scrollLeft = scroll;
      measured.current = centres.length > 0;
      return;
    }
    const start = strip.scrollLeft;
    const began = performance.now();
    let frame = requestAnimationFrame(advance);
    function advance(now: number) {
      const progress = Math.min(1, (now - began) / snapDuration);
      const eased = progress * progress * (3 - 2 * progress);
      if (strip) strip.scrollLeft = start + (scroll - start) * eased;
      if (progress < 1) frame = requestAnimationFrame(advance);
    }
    return () => cancelAnimationFrame(frame);
  }, [barFits, scroll, centres.length, motion?.dragging]);

  useLayoutEffect(() => () => clearTimeout(timer.current), []);

  function selectIndex(index: number) {
    if (index !== active) select(tabs[index]);
  }

  function onTabKey(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    const next = {
      ArrowLeft: Math.max(0, index - 1),
      ArrowRight: Math.min(tabs.length - 1, index + 1),
      Home: 0,
      End: tabs.length - 1,
    }[event.key];
    if (next === undefined) return;
    event.preventDefault();
    selectIndex(next);
    (track.current?.children[next] as HTMLButtonElement | undefined)?.focus({ preventScroll: true });
  }

  function handlers(surface: Surface) {
    return {
      onPointerDown(event: PointerEvent<HTMLDivElement>) {
        if (!event.isPrimary) {
          const current = drag.current;
          if (event.pointerType === "touch" && current?.surface === surface) {
            drag.current = null;
            if (current.horizontal) settle(active, current.height);
          }
          return;
        }
        if (event.button !== 0 || drag.current) return;
        const target = event.target as Element;
        if (event.defaultPrevented || !event.currentTarget.contains(target)) return;
        suppressClick.current = false;
        if (event.clientX < 24 || (surface === "content" && event.pointerType === "mouse")) return;
        if (target.closest('select, [data-gestures="full"] .leaflet-container') ||
            target.closest("input, textarea, [contenteditable]")?.contains(document.activeElement)) return;
        drag.current = {
          id: event.pointerId, surface, x: event.clientX, y: event.clientY, start: active,
          centre: alignEnds ? centre : bar.current?.scrollLeft ?? 0, time: event.timeStamp,
          width: Math.max(1, pager.current?.clientWidth ?? 1), height: pager.current?.offsetHeight ?? 0,
          horizontal: false,
        };
      },
      onPointerMove(event: PointerEvent<HTMLDivElement>) {
        const current = drag.current;
        if (!current || current.id !== event.pointerId || current.surface !== surface) return;
        const dx = event.clientX - current.x;
        const dy = event.clientY - current.y;
        if (!current.horizontal) {
          if (Math.hypot(dx, dy) < 10) return;
          if (Math.abs(dx) <= Math.abs(dy) * 1.35) {
            drag.current = null;
            return;
          }
          current.horizontal = true;
          suppressClick.current = true;
          clearTimeout(timer.current);
          event.currentTarget.setPointerCapture(event.pointerId);
        }

        const last = tabs.length - 1;
        const next = surface === "bar" && centres.length === tabs.length
          ? closest(centres, current.centre - dx)
          : Math.max(0, Math.min(last, current.start - dx / current.width));
        const movedTo = surface === "content"
          ? Math.max(current.start - 1, Math.min(current.start + 1, next))
          : next;
        position.current = movedTo;
        setMotion({ page: movedTo, from: movedTo, height: current.height, dragging: true });
        if (surface === "bar") selectIndex(Math.round(movedTo));
      },
      onPointerUp: finish,
      onPointerCancel: finish,
      onLostPointerCapture(event: PointerEvent<HTMLDivElement>) {
        // Transferring implicit touch capture from a child emits its own bubbling loss event.
        if (event.target === event.currentTarget) finish(event);
      },
      onPointerLeave(event: PointerEvent<HTMLDivElement>) {
        if (drag.current?.id === event.pointerId && !drag.current.horizontal) drag.current = null;
      },
      onClickCapture(event: MouseEvent) {
        if (event.detail && suppressClick.current) {
          event.preventDefault();
          event.stopPropagation();
          suppressClick.current = false;
        }
      },
    };
  }

  function finish(event: PointerEvent<HTMLDivElement>) {
    const current = drag.current;
    if (!current || current.id !== event.pointerId) return;
    drag.current = null;
    if (!current.horizontal) return;
    let next = active;
    if (current.surface === "content" && event.type === "pointerup") {
      const dx = event.clientX - current.x;
      const distance = Math.abs(dx);
      const flick = distance >= 24 && distance / Math.max(1, event.timeStamp - current.time) >= 0.45;
      if (distance >= Math.min(80, current.width * 0.22) || flick) {
        next = Math.max(0, Math.min(tabs.length - 1, current.start - Math.sign(dx)));
      }
    }
    if (current.surface === "bar") next = Math.round(position.current ?? page);
    settle(next, current.height);
  }

  function settle(next: number, height: number) {
    const from = position.current ?? page;
    position.current = null;
    selectIndex(next);
    if (REFINED && !reducedMotion()) return glide(from, next, height);
    setMotion({ page: next, from, height, dragging: false });
    timer.current = setTimeout(() => setMotion(null), snapDuration);
  }

  /** Moves the page, the titles, their colour and the line together. */
  function glide(from: number, next: number, height: number) {
    const began = performance.now();
    const advance = () => {
      const progress = Math.min(1, (performance.now() - began) / snapDuration);
      if (progress === 1) return setMotion(null);
      const eased = progress * progress * (3 - 2 * progress);
      setMotion({ page: from + (next - from) * eased, from, height, dragging: true });
      timer.current = setTimeout(advance, 1000 / 60);
    };
    clearTimeout(timer.current);
    advance();
  }

  return (
    <>
      <div ref={bar} className="profile-sections-bar tabs" role="tablist" data-icons={!!icon || undefined} data-fit-tabs={barFits || undefined}
        data-at-start={alignEnds && scroll <= minScroll + 1 || undefined} data-at-end={alignEnds && scroll >= maxScroll - 1 || undefined}
        aria-label={label} {...handlers("bar")}>
        <div ref={track} className="profile-sections-track" data-dragging={motion?.dragging || undefined}>
          {tabs.map((tab, index) => (
            <button type="button" role="tab" data-tab={tab} key={tab} aria-selected={index === active}
              style={{ "--profile-tab-accent": `${Math.max(0, 1 - Math.abs(index - page)) * 100}%` } as CSSProperties}
              tabIndex={index === active ? 0 : -1} onKeyDown={(event) => onTabKey(event, index)}
              onClick={() => REFINED && index !== active ? settle(index, pager.current?.offsetHeight ?? 0) : selectIndex(index)}>
              {REFINED ? <>
                {icon ? <span className="profile-section-icon" data-on={Math.abs(index - page) < .5 || undefined} aria-hidden="true">{icon(tab)}</span> : null}
                <span className="profile-section-title" style={{ backgroundImage: sweep(index, page) }}>{title(tab)}</span>
              </> : title(tab)}
            </button>
          ))}
          {REFINED ? <span className="profile-sections-line" aria-hidden="true" style={{ width: Math.round(line), left: centre }} /> : null}
        </div>
      </div>
      <div ref={pager} className="profile-sections-pager" data-dragging={motion?.dragging || undefined}
        data-moving={!!motion || undefined} style={{ minHeight: motion?.height }} {...handlers("content")}>
        {tabs.map((tab, index) => {
          if (index !== active && (!motion || ![left, right, Math.floor(motion.from), Math.ceil(motion.from)].includes(index))) return null;
          return (
            <div key={tab} className="profile-section-pane" inert={index !== active}
              aria-hidden={index !== active || undefined} style={{ left: `${(index - page) * 100}%` }}>
              {children(tab, index === active)}
            </div>
          );
        })}
      </div>
    </>
  );
}
