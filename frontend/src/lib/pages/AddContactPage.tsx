import { parseGroupInvite } from "#lib/group-invite";
import { queueConnectionScan } from "#lib/connection-scan";
import { parseConnectionQr } from "#lib/connection-qr";
import { takeAccepted } from "#lib/accepted-contact";
import { openScanPage, takeAddHandoff } from "#lib/add-handoff";
import { friendlyError } from "#lib/backend/errors";
import PersonIcon from "#lib/components/PersonIcon";
import { Fragment, useCallback, useEffect, useLayoutEffect, useRef, useState, type FormEvent, type PointerEvent, type ReactNode } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { easeInOut, easeOut, fadeDuration, freezeClone, motionSettled, pageDuration, reducedMotion, setMotionHint, smallDuration } from "#lib/motion";
import { REFINED } from "#lib/refined";
import { useStore } from "#lib/store";
import "./AddContactPage.css";
import Icon from "#lib/components/Icon";
import ContactForm from "#lib/components/ContactForm";
import ProfileCard from "#lib/components/ProfileCard";
import PlatformIcon, { linkText, platformName } from "#lib/components/PlatformIcon";
import { sectionHref } from "#lib/navigation";
import { goto, usePage } from "#lib/router";
import { circleContext } from "#lib/circles";
import { contactPerson, contactsInCity, CONTACT_PREFIX } from "#lib/contact-cards";
import { isProfileLink, profileLinkAccount } from "#lib/private-messengers";
import { REVEAL_TRAVEL, animateReveal, type RevealAnimation } from "#lib/reveal-flow";
import { personCardOrder } from "#lib/layout-motion";
import { populationPeople } from "#lib/population-state";
import { demoSettings } from "#lib/demo-settings";
import { classifyContactInput } from "#lib/contact-input";
import { parseContactLink, platformInfo, sameAccount, typedAccount, type ParsedContactLink, type TypedPlatform } from "#lib/contact-links";
import { cameraProblem, loadQrDecoder, openRearCamera, scanVideo, type CameraProblem } from "#lib/qr-scanner";
import {
  demo,
  saveDemo,
  notify,
  emptyDraft,
  draftFromContact,
  contactDisplayName,
  type ContactDraft,
} from "#lib/demo";
import { socialHubPerson } from "#lib/contact-input";
import { formPlatforms } from "#lib/components/ContactForm";
import type { AccountSource, LinkedAccount, Person } from "#lib/types";
import { avatarSrc } from "#lib/media";
import { t, type PlainMessageKey } from "#lib/i18n";

/** A message with line breaks ("\n") as text lines separated by <br>. */
function Lines({ text }: { text: string }) {
  return <>{text.split("\n").map((line, i) => <Fragment key={i}>{i ? <br /> : null}{line}</Fragment>)}</>;
}

interface Props {
  initialView?: "scan" | "manual" | "add-platform";
  /** Open the camera when the scanner shows (previews pass false). */
  camera?: boolean;
  peopleBehind?: ReactNode;
  inSheet?: boolean;
}

type Mode = "scan" | "form" | "requested";
/** How the next view change moves: enter slides in from the right or rises from the sheet; the old view stays under, slides out right, or fades. */
type ViewMotion = { enter: "right" | "fade" | "none" | { up: number; drag?: boolean }; exit: "stay" | "right" | "down" | "fade" | "none" };

/** Keyed view wrapper motion for the add-contact panel (scanner ↔ form ↔ confirmation). */
function useViewMotion() {
  const next = useRef<ViewMotion | null>(null);
  const current = useRef<HTMLElement | null>(null);
  const mounted = useRef(false);
  const ref = useCallback((node: HTMLElement | null) => {
    const old = current.current;
    // The first view arrives with the section transition; only later view changes animate here.
    if (node && !mounted.current) {
      mounted.current = true;
      current.current = node;
      return;
    }
    current.current = node;
    const motion = next.current ?? { enter: "fade", exit: "none" };
    const reduced = reducedMotion();
    if (old && !node) {
      if (motion.exit === "none") return;
      const parent = old.parentElement ?? document.body;
      const under = motion.exit === "stay" && !reduced;
      const clone = freezeClone(old, parent, under ? parent.firstChild : null);
      clone.style.zIndex = under ? "0" : "2";
      clone.style.overflow = "hidden";
      clone.style.borderRadius = getComputedStyle(parent).borderRadius;
      const keyframes = reduced || motion.exit === "fade"
        ? [{ opacity: 1 }, { opacity: 0 }]
        : motion.exit === "right"
          ? [{ transform: "translateX(0)" }, { transform: `translateX(${Math.ceil(innerWidth - old.getBoundingClientRect().left)}px)` }]
          : motion.exit === "down"
            ? // The form sinks back into the bottom sheet it rose from.
              [{ transform: "translateY(0)" }, { transform: `translateY(${Math.ceil(innerHeight - old.getBoundingClientRect().top)}px)` }]
            : [{ opacity: 1 }, { opacity: 1 }];
      clone
        .animate(keyframes, { duration: reduced ? fadeDuration : pageDuration, easing: easeInOut, fill: "forwards" })
        .finished.then(() => clone.remove(), () => clone.remove());
      return;
    }
    if (!node) return;
    next.current = null;
    const enter = motion.enter;
    if (enter === "none") return;
    if (reduced || enter === "fade") {
      node.animate([{ opacity: 0 }, { opacity: 1 }], { duration: reduced ? fadeDuration : smallDuration, easing: easeInOut });
    } else if (enter === "right") {
      const distance = Math.ceil(innerWidth - node.getBoundingClientRect().left);
      node.animate([{ transform: `translateX(${distance}px)` }, { transform: "translateX(0)" }], { duration: pageDuration, easing: easeInOut });
    } else {
      // Rise from where the bottom sheet is (or was released) into place.
      node.animate([{ transform: `translateY(${Math.max(0, enter.up)}px)` }, { transform: "translateY(0)" }], {
        duration: enter.drag ? 300 : pageDuration,
        easing: enter.drag ? easeOut : easeInOut,
      });
    }
  }, []);
  return { ref, next };
}
/** What to show for each camera problem (qr-scanner.ts `cameraProblem`). */
const CAMERA_TEXT: Record<CameraProblem, PlainMessageKey> = {
  unsupported: "addContact.cameraUnsupported",
  insecure: "addContact.cameraInsecure",
  denied: "addContact.cameraDenied",
  missing: "addContact.cameraMissing",
  busy: "addContact.cameraBusy",
  failed: "addContact.cameraFailed",
};
type CameraState = { status: "idle" | "starting" | "live" } | { status: "problem"; problem: CameraProblem | "decoder" };

function toAccount(parsed: ParsedContactLink, via: AccountSource): LinkedAccount {
  const account: LinkedAccount = { ...parsed, id: crypto.randomUUID(), addedAt: new Date().toISOString(), via };
  for (const key of Object.keys(account) as (keyof LinkedAccount)[]) if (account[key] === undefined) delete account[key];
  return account;
}

/**
 * Desktop/laptop (fine pointer with hover, no touch, desktop layout): the scanner starts
 * minimized and the camera only opens on request. Phones and tablets (touch, or a narrow
 * window) open the camera right away. Never decided from the user agent.
 */
export function scannerStartsMinimized() {
  if (typeof window === "undefined" || typeof matchMedia !== "function") return false;
  return matchMedia("(pointer: fine) and (hover: hover) and (min-width: 900px)").matches && navigator.maxTouchPoints === 0;
}

export default function AddContactPage({ initialView = "scan", camera = true, peopleBehind, inSheet = false }: Props) {
  useStore();
  const page = usePage();
  const editId = page.url.searchParams.get("edit") ?? undefined;
  const editing = editId ? demo.contacts.find((contact) => contact.id === editId) : undefined;
  // Just accepted a connection request in People: "where you met" for them, prefilled with the
  // private name and photo they sent (docs/specs/invite-links.md).
  const [accepted] = useState(() => (editing || initialView !== "scan" ? null : takeAccepted()));
  // Found on the refined "Share my profile" page (lib/add-handoff.ts): goes on from there.
  const [handed] = useState(() => (editing || initialView !== "scan" || accepted ? null : takeAddHandoff()));
  const [handing, setHanding] = useState(!!handed && handed.kind !== "form");
  const [mode, setMode] = useState<Mode>(editing || initialView !== "scan" || accepted || handed?.kind === "form" ? "form" : "scan");
  const [draft, setDraft] = useState<ContactDraft | null>(() =>
    editing ? draftFromContact(editing) : accepted
      ? { ...emptyDraft(), name: accepted.name, accounts: [profileLinkAccount(accepted.personId)] }
      : initialView !== "scan" || handed?.kind === "form" ? emptyDraft() : null,
  );
  // Nothing to go on from: the refined design scans on "Share my profile". Before the first paint.
  const [toScanPage] = useState(REFINED && inSheet && mode === "scan" && !handed);
  useLayoutEffect(() => { if (toScanPage) openScanPage(); }, []);
  const [scanPlatform, setScanPlatform] = useState<TypedPlatform | null>(null);
  const [focusName, setFocusName] = useState(false);
  const connections = backend().connectionCodes;
  const canSearch = !REAL_BACKEND || (backend().canSearchPeople?.() ?? false);
  const [matches, setMatches] = useState<Person[]>([]);
  const scanning = useRef(false);
  const [query, setQuery] = useState("");
  const [entryError, setEntryError] = useState("");
  const [message, setMessage] = useState("");
  const [candidate, setCandidate] = useState<Person | null>(null);
  const [cameraState, setCameraState] = useState<CameraState>({ status: "idle" });
  const [cameraAttempt, setCameraAttempt] = useState(0);
  // Desktop: the scan area starts minimized (no camera request until it is clicked).
  // The plus button opens the QR scanner directly, on every device.
  const [scanOpen, setScanOpen] = useState(true);
  /** Scanner ↔ contact form: both on screen, tied to the drag (lib/reveal-flow.ts). */
  const [transitioning, setTransitioning] = useState(false);
  const flowRef = useRef<HTMLDivElement>(null);
  const reveal = useRef(mode === "form" ? 1 : 0);
  const revealAnimation = useRef<RevealAnimation | null>(null);
  /** A scanned SocialHub QR: the request is sent when the prefilled contact is saved. */
  const [pendingConnect, setPendingConnect] = useState<{ token?: string; personId?: string; name: string } | null>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const cameraAreaRef = useRef<HTMLDivElement>(null);
  const searchRef = useRef<HTMLInputElement>(null);
  const expandFrom = useRef<DOMRect | null>(null);
  const view = useViewMotion();
  // A stable ref: the keyed view motion must only see real mounts and unmounts.
  const viewRef = view.ref;
  const flowNode = useCallback((node: HTMLDivElement | null) => {
    viewRef(node);
    flowRef.current = node;
    node?.style.setProperty("--reveal", String(reveal.current));
  }, [viewRef]);
  const drag = useRef<{ id: number; y: number; dy: number; moved: boolean; lastY: number; lastT: number; velocity: number; start?: number } | null>(null);
  const suppressClick = useRef(false);
  const draftRef = useRef(draft);
  draftRef.current = draft;

  useEffect(() => {
    if (!accepted?.photo) return;
    let active = true;
    void fetch(accepted.photo).then((response) => response.blob()).then((photo) => {
      if (active) setDraft((current) => (current && !current.photo ? { ...current, photo } : current));
    }).catch(() => {});
    return () => { active = false; };
  }, []);

  useEffect(() => {
    if (initialView === "add-platform" && !editing) setScanPlatform("instagram");
    if (initialView === "add-platform") changeMode("scan");
  }, []);

  useEffect(() => {
    if (!handed) return;
    // After the sheet around the page has taken the focus.
    if (handed.kind === "form") requestAnimationFrame(() => setFocusName(true));
    else if (handed.kind === "person") select(handed.person);
    else if (handed.kind === "account" ? !accept(handed.parsed, handed.via) : !scanned(handed.text)) setHanding(false);
  }, []);
  // The camera stays off until what was handed over is in the form.
  useEffect(() => { if (mode === "form") setHanding(false); }, [mode]);

  // Editing another contact through the URL replaces the draft.
  useEffect(() => {
    if (!editId) return;
    const contact = demo.contacts.find((item) => item.id === editId);
    if (contact) {
      setDraft(draftFromContact(contact));
      changeMode("form");
    }
  }, [editId]);

  useEffect(() => {
    if (!REAL_BACKEND || !canSearch || scanPlatform || !/^[a-z0-9_]{2,40}$/i.test(query.trim().replace(/^@/, ""))) return;
    let active = true;
    const timer = setTimeout(() => {
      void backend().searchPeople?.(query.trim().replace(/^@/, "")).then((people) => {
        if (active) setMatches(people);
      }).catch(() => { if (active) setMatches([]); });
    }, 250);
    return () => { active = false; clearTimeout(timer); };
  }, [canSearch, query, scanPlatform]);


  const peopleCity = circleContext(demo.me).city;
  const ownContacts = demo.contacts.filter((contact) => !isProfileLink(contact, demo.people));
  const asideContacts = REAL_BACKEND ? ownContacts : contactsInCity(ownContacts, peopleCity);
  const contactPeople = REAL_BACKEND ? demo.people.filter((person) => person.id.startsWith("acct:")) : demo.people;
  // The column keeps the People grid's order (read once, as the grid is still on screen
  // when this page first renders), so each card moves to its new place without reshuffling.
  const [peopleOrder] = useState(() => (typeof document === "undefined" ? [] : personCardOrder()));
  const asidePeople = peopleBehind || inSheet ? [] : (() => {
    const people = REAL_BACKEND
      ? contactPeople.filter((person) => person.connected || person.following)
      : populationPeople(contactPeople, demoSettings.nearbyPeople);
    const all = [...asideContacts.map(contactPerson), ...people];
    const rank = new Map(peopleOrder.map((id, index) => [id, index]));
    return all
      .map((person, index) => ({ person, index }))
      .sort((a, b) => (rank.get(a.person.id) ?? peopleOrder.length + a.index) - (rank.get(b.person.id) ?? peopleOrder.length + b.index))
      .map(({ person }) => person);
  })();

  /** A scanned/pasted/typed account: start or extend the draft and show the form. */
  function accept(parsed: ParsedContactLink, via: AccountSource) {
    const current = draftRef.current;
    if (current?.accounts.some((account) => sameAccount(account, parsed))) {
      setMessage(t("addContact.alreadyLinked", { platform: platformName(parsed.platform) }));
      return false;
    }
    const next = current ?? emptyDraft();
    setDraft({ ...next, accounts: [...next.accounts, toAccount(parsed, via)] });
    setFocusName(!next.name.trim());
    view.next.current = { enter: "right", exit: "stay" };
    setScanPlatform(null);
    setQuery("");
    setEntryError("");
    setMessage("");
    changeMode("form");
    navigator.vibrate?.(30);
    return true;
  }

  /** A SocialHub person found by username: the same prefilled contact form as a scan. */
  function select(person: Person) {
    if (!REAL_BACKEND) {
      void prefillFromPerson(person);
      return;
    }
    setPendingConnect({ personId: person.id, name: person.name });
    startPrefilled({ ...emptyDraft(), name: person.name, accounts: [profileLinkAccount(person.id)] });
  }

  /** Decoded QR text: a SocialHub profile opens the connection request, anything else links an account. */
  function scanned(text: string) {
    // A group's QR code opens its invite link with a fresh page load (a member goes to the chat).
    const link = !scanPlatform && URL.canParse(text) ? new URL(text) : null;
    if (link && link.origin === window.location.origin && parseGroupInvite(link.pathname, link.hash)) {
      window.location.assign(link);
      return true;
    }
    const code = REAL_BACKEND && !scanPlatform && connections ? parseConnectionQr(text) : null;
    if (code) {
      queueConnectionScan(code);
      return true;
    }
    const person = !REAL_BACKEND && socialHubPerson(text, contactPeople, window.location.origin);
    if (person) {
      void prefillFromPerson(person);
      return true;
    }
    const parsed = parseContactLink(text);
    return parsed ? accept(parsed, "camera") : false;
  }
  /** The fixtures demo: what a fixture person shares, as the scanned private profile. */
  async function prefillFromPerson(person: Person) {
    const handle = person.handle.replace(/^@/, "");
    const shared: LinkedAccount[] = [];
    const signal = typedAccount("signal", `${handle}.01`);
    if (!("error" in signal)) shared.push({ ...toAccount(signal, "shared") });
    const email = parseContactLink(`mailto:${handle}@example.test`);
    if (email) shared.push(toAccount(email, "shared"));
    const city = person.homeCity ?? person.location;
    // Only a real photo is copied; the generated avatar is never saved as a contact photo.
    const photo = person.avatar
      ? await fetch(avatarSrc(person)).then((response) => (response.ok ? response.blob() : undefined)).catch(() => undefined)
      : undefined;
    setPendingConnect({ personId: person.id, name: person.name });
    startPrefilled({
      ...emptyDraft(),
      name: person.name,
      homeCities: city ? [[city, person.country].filter(Boolean).join(", ")] : [],
      accounts: [profileLinkAccount(person.id), ...shared],
      photo,
    });
  }

  /** Start the form with a prefilled draft and run the transition up. */
  function startPrefilled(next: ContactDraft) {
    // The transition below reads the ref: it must see the prefilled draft, not an empty one.
    draftRef.current = next;
    setDraft(next);
    setFocusName(false);
    setScanPlatform(null);
    setQuery("");
    setMessage("");
    navigator.vibrate?.(30);
    runReveal(1);
  }

  const scannedRef = useRef(scanned);
  scannedRef.current = scanned;

  // Camera: requested only while the scanner shows, released when it closes or a code is read.
  useEffect(() => {
    if (toScanPage || mode !== "scan" || transitioning || handing || !camera || !scanOpen) return;
    const abort = new AbortController();
    let stream: MediaStream | null = null;
    setCameraState({ status: "starting" });
    (async () => {
      try {
        // Start the camera only once the scan screen is in place (no work during the slide).
        const decoding = loadQrDecoder().catch(() => null);
        await motionSettled(videoRef.current);
        if (abort.signal.aborted) return;
        const [media, decoder] = await Promise.all([openRearCamera(), decoding]);
        stream = media;
        if (abort.signal.aborted) return;
        if (!decoder) {
          setCameraState({ status: "problem", problem: "decoder" });
          return;
        }
        const video = videoRef.current!;
        video.srcObject = media;
        await video.play().catch(() => undefined);
        if (abort.signal.aborted) return;
        setCameraState({ status: "live" });
        scanVideo(video, decoder, (text) => scannedRef.current(text) && abort.abort(), abort.signal);
      } catch (error) {
        if (abort.signal.aborted) return;
        const name = (error as { name?: string })?.name;
        setCameraState({
          status: "problem",
          problem: name === "InsecureContext" ? "insecure" : name === "Unsupported" ? "unsupported" : cameraProblem(error),
        });
      }
    })();
    return () => {
      abort.abort();
      stream?.getTracks().forEach((track) => track.stop());
      if (videoRef.current) videoRef.current.srcObject = null;
    };
  }, [mode, transitioning, handing, camera, cameraAttempt, scanOpen]);

  // Minimized scanner (desktop): the username search is the main action.
  useEffect(() => {
    if (mode === "scan" && !scanOpen) searchRef.current?.focus({ preventScroll: true });
  }, [mode, scanOpen]);

  /** Click on the minimized scan area: grow it into the camera view, then open the camera. */
  function expandScanner() {
    expandFrom.current = cameraAreaRef.current?.getBoundingClientRect() ?? null;
    setScanOpen(true);
  }
  useLayoutEffect(() => {
    const from = expandFrom.current, area = cameraAreaRef.current;
    expandFrom.current = null;
    if (!from || !area || reducedMotion()) return;
    const to = area.getBoundingClientRect();
    // Size and corners animate together; the camera starts once this settles (motionSettled).
    area.animate(
      [
        { flexGrow: 0, alignSelf: "center", width: `${from.width}px`, height: `${from.height}px`, marginTop: `${from.top - to.top}px`, borderRadius: "22px" },
        { flexGrow: 0, alignSelf: "center", width: `${to.width}px`, height: `${to.height}px`, marginTop: "0px", borderRadius: "0px" },
      ],
      { duration: pageDuration, easing: easeInOut },
    );
  }, [scanOpen]);

  const input = scanPlatform || !canSearch ? null : classifyContactInput(query, REAL_BACKEND ? [] : contactPeople, typeof window === "undefined" ? undefined : window.location.origin);
  const searchResults = REAL_BACKEND && canSearch && !scanPlatform ? matches : input && "matches" in input ? input.matches : [];
  const platformParsed = scanPlatform && query.trim() ? parseContactLink(query) : null;
  const platformLink = platformParsed && platformParsed.platform !== "text" ? platformParsed : null;

  function chooseTyped(platform: TypedPlatform) {
    const parsed = typedAccount(platform, query);
    if ("error" in parsed) setEntryError(linkText(parsed.error));
    else accept(parsed, "typed");
  }

  function submitEntry(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (scanPlatform) {
      if (platformLink) accept(platformLink, "paste");
      else if (query.trim()) chooseTyped(scanPlatform);
      return;
    }
    if (!input) return;
    if (input.kind === "link") accept(input.parsed, "paste");
    else if (input.kind === "socialhub-link") select(input.person);
    else if (input.kind === "handle" || input.kind === "phone") setEntryError(t("addContact.chooseAppError"));
  }

  /** Any other view change ends a running scanner ↔ form transition first (no late overwrite). */
  function changeMode(next: Mode) {
    revealAnimation.current?.cancel();
    revealAnimation.current = null;
    setTransitioning(false);
    setReveal(next === "form" ? 1 : 0);
    setMode(next);
  }

  /** Set the transition progress (0 = scanner, 1 = contact form) on the flow element. */
  function setReveal(progress: number) {
    reveal.current = progress;
    flowRef.current?.style.setProperty("--reveal", String(progress));
  }
  /** Mount both views for a transition and measure the distances it covers. */
  function beginTransition() {
    revealAnimation.current?.cancel();
    if (!draftRef.current) {
      const empty = emptyDraft();
      draftRef.current = empty;
      setDraft(empty);
    }
    setTransitioning(true);
  }
  useLayoutEffect(() => {
    const flow = flowRef.current;
    if (!transitioning || !flow) return;
    const height = flow.clientHeight;
    const sheet = flow.querySelector<HTMLElement>(".manual-entry");
    // The sheet's circle ends as the form's header circle (36.6875rem wide, top -26.5rem).
    const rem = parseFloat(getComputedStyle(document.documentElement).fontSize) || 16;
    const sheetTop = sheet ? sheet.offsetTop : height;
    flow.style.setProperty("--circle-travel", `${-26.5 * rem - sheetTop}px`);
    flow.style.setProperty("--lift", `${-height * REVEAL_TRAVEL}px`);
    setReveal(reveal.current);
  }, [transitioning]);
  /** Animate to the scanner (0) or the form (1) from wherever the progress is now. */
  function runReveal(to: 0 | 1, velocity = 0) {
    if (!transitioning) beginTransition();
    revealAnimation.current?.cancel();
    revealAnimation.current = animateReveal(reveal.current, to, setReveal, () => {
      revealAnimation.current = null;
      setReveal(to);
      setTransitioning(false);
      if (to === 1) {
        setMode("form");
      } else {
        setMode("scan");
        setFocusName(false);
      }
    }, velocity);
  }

  /** Tap on the sheet: the same transition, run by itself. */
  function openFromSheet() {
    setScanPlatform(null);
    setQuery("");
    setEntryError("");
    setMessage("");
    if (!draftRef.current) setFocusName(true);
    runReveal(1);
  }

  /** Drag on the sheet (up) or the form's top band (down): progress follows the pointer. */
  function flowDown(event: PointerEvent<HTMLElement>) {
    if (event.button !== 0) return;
    suppressClick.current = false;
    drag.current = { id: event.pointerId, y: event.clientY, dy: 0, moved: false, lastY: event.clientY, lastT: event.timeStamp, velocity: 0 };
    event.currentTarget.setPointerCapture?.(event.pointerId);
  }
  function flowMove(event: PointerEvent<HTMLElement>) {
    const current = drag.current;
    if (!current || current.id !== event.pointerId) return;
    const dy = event.clientY - current.y;
    if (!current.moved && Math.abs(dy) < 6) return;
    if (!current.moved) {
      current.moved = true;
      current.start = reveal.current;
      beginTransition();
    }
    const travel = (flowRef.current?.clientHeight ?? innerHeight) * REVEAL_TRAVEL;
    setReveal(Math.min(1, Math.max(0, (current.start ?? 0) - dy / travel)));
    const elapsed = Math.max(1, event.timeStamp - current.lastT);
    current.velocity = (event.clientY - current.lastY) / elapsed;
    current.lastY = event.clientY;
    current.lastT = event.timeStamp;
  }
  function flowUp(event: PointerEvent<HTMLElement>, cancelled = false) {
    const current = drag.current;
    drag.current = null;
    if (!current?.moved) return;
    // A drag never also counts as a tap.
    suppressClick.current = true;
    const progress = reveal.current;
    const towardForm = !cancelled && (current.velocity < -0.45 || (current.velocity <= 0.45 && progress > 0.4));
    runReveal(towardForm ? 1 : 0, Math.abs(current.velocity));
  }

  function openForm() {
    setScanPlatform(null);
    setQuery("");
    setEntryError("");
    setMessage("");
    if (!draftRef.current) {
      setDraft(emptyDraft());
      setFocusName(true);
    } else setFocusName(false);
    changeMode("form");
  }

  function addPlatform(platform: TypedPlatform) {
    view.next.current = { enter: "right", exit: "stay" };
    setScanPlatform(platform);
    setQuery("");
    setEntryError("");
    setMessage("");
    changeMode("scan");
  }

  async function save() {
    const current = draftRef.current;
    if (!current) return;
    const data = backend();
    let contact;
    try {
      contact = await data.contacts.save(current, editing?.id);
    } catch (error) {
      notify(t("addContact.saveFailed", { error: (error as Error).message }));
      return;
    }
    if (pendingConnect) {
      sendConnection(pendingConnect);
      return;
    }
    // `savedWhere` is "to your account" when signed in, else "in this browser".
    const inAccount = data.savedWhere === "to your account"; // i18n-ignore
    notify(editing
      ? t(inAccount ? "addContact.updatedAccount" : "addContact.updatedBrowser")
      : t(inAccount ? "addContact.savedAccount" : "addContact.savedBrowser"));
    setMotionHint("crossfade");
    // Keep the form on screen underneath while the saved profile crossfades in.
    goto(sectionHref("people", { preservePanel: false, query: { panel: `contact:${contact.id}`, edit: null } }));
  }

  /** "Close": leave the create flow (an edit returns to the saved contact). */
  function cancelForm() {
    goto(
      editing
        ? sectionHref("people", { preservePanel: false, query: { panel: `contact:${editing.id}`, edit: null } })
        : sectionHref("people", { preservePanel: false, query: { edit: null } }),
    );
  }


  /** Breadcrumb "< Add contact": back to the scan screen, keeping the form state. */
  function formToScan() {
    setScanPlatform(null);
    setMessage("");
    runReveal(0);
  }

  /** Breadcrumb while scanning another platform: back to the form (reverse of the slide-in). */
  function platformScanToForm() {
    view.next.current = { enter: "none", exit: "right" };
    setScanPlatform(null);
    setQuery("");
    setEntryError("");
    setMessage("");
    setFocusName(false);
    changeMode("form");
  }

  /** After saving the prefilled contact: send the connection request as before. */
  function sendConnection(target: { token?: string; personId?: string; name: string }) {
    const done = () => {
      setCandidate({ id: target.personId ?? "scanned", name: target.name, handle: "", location: "", tagline: "", about: "", avatar: "", cover: "",
        connected: false, following: false, mutual: 0, interests: [] });
      setPendingConnect(null);
      view.next.current = { enter: "fade", exit: "fade" };
      changeMode("requested");
    };
    if (target.token && connections) {
      if (scanning.current) return;
      scanning.current = true;
      void connections.scan(target.token).then(done, (error: Error) => {
        if (error.message === "profile_required") return;
        const expired = /unavailable|expired/.test(error.message);
        notify(expired ? t("addContact.qrExpiredSaved") : friendlyError(error, t("addContact.qrConnectFailed")));
      }).finally(() => { scanning.current = false; });
      return;
    }
    const remote = backend().requestConnection;
    if (remote && target.personId) {
      void remote(target.personId).then(() => { done(); notify(t("addContact.requestSent")); }, (error: Error) => notify(error.message));
      return;
    }
    if (target.personId) demo.meetingRequests[target.personId] = t("addContact.openedFromQr");
    saveDemo();
    done();
    notify(t("addContact.demoSavedAndSent"));
  }

  const duplicate = draft
    ? demo.contacts.find(
        (contact) =>
          contact.id !== editing?.id &&
          contact.accounts?.some((saved) => draft.accounts.some((account) => sameAccount(saved, account))),
      )
    : undefined;
  const scanPlatformName = scanPlatform ? platformInfo[scanPlatform].name : "";
  const backToForm = !!draft;
  const peopleHref = sectionHref("people", { preservePanel: false, query: { edit: null } });
  /**
   * One navigation control: a back button at the top left, labelled with its destination.
   * Swipe down on the form returns to the scanner.
   */
  const back: { label: string; text: string; onClick: () => void } =
    mode === "form" && draft && editing
      ? { label: t("addContact.backTo", { name: contactDisplayName(editing) }), text: contactDisplayName(editing).split(" ")[0], onClick: cancelForm }
      : mode === "form" && draft && accepted
        ? { label: t("addContact.backToPeople"), text: t("common.people"), onClick: () => void goto(peopleHref) }
      : mode === "form" && draft
        ? { label: t("addContact.backToScanner"), text: t("addContact.backScan"), onClick: formToScan }
        : mode === "scan" && scanPlatform && draft
          ? { label: t("addContact.backToForm"), text: t("addContact.backContact"), onClick: platformScanToForm }
          : { label: t("addContact.backToPeople"), text: t("common.people"), onClick: () => void goto(peopleHref) };

  const requestedView = candidate && (
          <section aria-labelledby="saved-title" className="sc-addcontactpage saved">
            <span aria-hidden="true" className="sc-addcontactpage success-mark">✓</span>
            <span className="sc-addcontactpage eyebrow">{t("addContact.requestedEyebrow")}</span>
            <h1 id="saved-title" className="sc-addcontactpage">{t("addContact.requestSent")}</h1>
            <p className="sc-addcontactpage">
              {t("addContact.requestedWaiting", { name: candidate.name.split(" ")[0] })}
            </p>
            <a href={sectionHref("people", { preservePanel: false, query: { edit: null } })} className="sc-addcontactpage primary-action">
              {t("addContact.backToPeople")} <span aria-hidden="true">↗</span>
            </a>
            <button type="button" onClick={() => { view.next.current = { enter: "fade", exit: "fade" }; changeMode("scan"); setQuery(""); setCandidate(null); }} className="sc-addcontactpage secondary-action">
              {t("addContact.addAnother")}
            </button>
            {!REAL_BACKEND ? <small className="sc-addcontactpage">{t("addContact.demoNothingSent")}</small> : null}
          </section>
  );
  const scannerView = (
          <section
            aria-labelledby="scan-title"
            className={["sc-addcontactpage", "scanner", cameraState.status === "live" ? "live" : "", scanOpen ? "" : "minimized"].filter(Boolean).join(" ")}
            data-platform={scanPlatform ?? undefined}
          >
            {/* The coloured top area is the camera view, clipped by the wireframe's curved edge. */}
            <div ref={cameraAreaRef} className="sc-addcontactpage camera-area" data-camera={scanOpen ? cameraState.status : "minimized"}>
              {!scanOpen ? (
                <button type="button" onClick={expandScanner} className="sc-addcontactpage scan-expand">
                  <Icon name="camera" />
                  <span>{t("addContact.clickToScan")}</span>
                </button>
              ) : null}
              <video
                ref={videoRef}
                autoPlay
                playsInline
                muted
                aria-label={t("addContact.a11yCameraPreview")}
                data-live={cameraState.status === "live"}
                className="sc-addcontactpage"
              />
              <span aria-hidden="true" className="sc-addcontactpage camera-shade"></span>
              <span aria-hidden="true" className="sc-addcontactpage scan-guide">
                <span className="sc-addcontactpage scan-corner top-left"></span>
                <span className="sc-addcontactpage scan-corner top-right"></span>
                <span className="sc-addcontactpage scan-corner bottom-left"></span>
                <span className="sc-addcontactpage scan-corner bottom-right"></span>
              </span>
              {scanOpen && cameraState.status !== "live" ? (
                <span className="sc-addcontactpage camera-state">
                  <span className="sc-addcontactpage camera-icon">
                    <Icon name="camera" />
                  </span>
                  <span role="status" className="sc-addcontactpage camera-note">
                    {cameraState.status === "starting"
                      ? t("addContact.cameraOpening")
                      : cameraState.status === "problem"
                        ? cameraState.problem === "decoder"
                          ? t("addContact.decoderFailed")
                          : REAL_BACKEND && !canSearch && !scanPlatform
                            ? t("addContact.cameraUnavailablePhoto")
                            : t(CAMERA_TEXT[cameraState.problem])
                        : t("addContact.cameraOff")}
                  </span>
                  {camera && cameraState.status === "problem" && !["insecure", "unsupported"].includes(cameraState.problem) ? (
                    <button type="button" className="sc-addcontactpage retry" onClick={() => setCameraAttempt((n) => n + 1)}>
                      {t("addContact.cameraRetry")}
                    </button>
                  ) : null}
                </span>
              ) : null}
              {message ? (
                <p role="status" className="sc-addcontactpage camera-message">
                  {message}
                </p>
              ) : null}
            </div>
            <h1 id="scan-title" className="sc-addcontactpage">
              {REAL_BACKEND ? t("addContact.scanTitle") : t("addContact.scanTitleNfc")}
            </h1>
            <div className="sc-addcontactpage scan-lower">
            <p className="sc-addcontactpage scan-instruction">
              <Lines text={scanPlatform
                ? t("addContact.scanPlatformInstruction", { platform: scanPlatformName })
                : canSearch ? t("addContact.scanInstructionSearch") : t("addContact.scanInstruction")} />
            </p>
            {message && connections ? <p role="status">{message}</p> : null}
            {scanPlatform || canSearch ? <form className="sc-addcontactpage search-area" onSubmit={submitEntry} noValidate>
              <label className="sc-addcontactpage">
                <span className="sc-addcontactpage sr-only">
                  {scanPlatform ? t("addContact.enterPlatformUsername", { platform: scanPlatformName }) : t("addContact.searchUsername")}
                </span>
                <input
                  ref={searchRef}
                  placeholder={scanPlatform ? t(scanPlatform === "whatsapp" ? "addContact.platformUsernameOrNumber" : "addContact.platformUsername", { platform: scanPlatformName }) : t("addContact.searchUsername")}
                  value={query}
                  autoComplete="off"
                  autoCapitalize="none"
                  autoCorrect="off"
                  spellCheck={false}
                  enterKeyHint="go"
                  aria-invalid={!!entryError}
                  onChange={(event) => {
                    setQuery(event.currentTarget.value);
                    setMatches([]);
                    setEntryError("");
                  }}
                  className="sc-addcontactpage"
                />
              </label>
              <div className="sc-addcontactpage entry-results" aria-live="polite">
                {scanPlatform && query.trim() ? (
                  <button type="submit" className="sc-addcontactpage detected">
                    <PlatformIcon platform={platformLink?.platform ?? scanPlatform} size={32} />
                    <span>
                      {t("addContact.addAccount", {
                        platform: platformName(platformLink?.platform ?? scanPlatform),
                        account: platformLink ? linkText(platformLink.label) : query.trim().startsWith("@") || scanPlatform === "whatsapp" ? query.trim() : `@${query.trim()}`, // i18n-ignore
                      })}
                    </span>
                  </button>
                ) : null}
                {input?.kind === "link" ? (
                  <button type="submit" className="sc-addcontactpage detected">
                    <PlatformIcon platform={input.parsed.platform} size={32} />
                    <span>
                      {t("addContact.addAccount", { platform: platformName(input.parsed.platform), account: linkText(input.parsed.label) })}
                    </span>
                  </button>
                ) : null}
                {input?.kind === "socialhub-link" ? (
                  <button type="button" className="sc-addcontactpage detected" onClick={() => select(input.person)}>
                    <img src={avatarSrc(input.person)} alt="" />
                    <span>{t("addContact.openOnSocialHub", { name: input.person.name })}</span>
                  </button>
                ) : null}
                {input && (input.kind === "handle" || input.kind === "phone") ? (
                  <div className="sc-addcontactpage platform-choices" role="group" aria-label={t("addContact.a11yWhichApp")}>
                    {formPlatforms.map((platform) => (
                      <button key={platform} type="button" aria-label={platformInfo[platform].name} title={platformInfo[platform].name} onClick={() => chooseTyped(platform)} className="sc-addcontactpage">
                        <PlatformIcon platform={platform} />
                      </button>
                    ))}
                  </div>
                ) : null}
                {entryError ? (
                  <p role="alert" className="sc-addcontactpage entry-error">
                    {entryError}
                  </p>
                ) : null}
                {searchResults.length ? (
                  <div aria-label={t("addContact.a11ySearchResults")} className="sc-addcontactpage results">
                    {searchResults.map((person) => (
                      <button key={person.id} type="button" onClick={() => select(person)} className="sc-addcontactpage person-result">
                        <img src={avatarSrc(person)} alt="" className="sc-addcontactpage" />
                        <span className="sc-addcontactpage">
                          <strong className="sc-addcontactpage">{person.name}</strong>
                          <small className="sc-addcontactpage">
                            @{person.handle} · {person.location}
                          </small>
                        </span>
                        <span aria-hidden="true" className="sc-addcontactpage">
                          ↗
                        </span>
                      </button>
                    ))}
                  </div>
                ) : input?.kind === "text" && query.trim().length >= 2 ? (
                  <p className="sc-addcontactpage no-results">{t("addContact.noResults")}</p>
                ) : null}
              </div>
            </form> : null}
            {!scanPlatform && !backToForm && !query && (
              <a className="scan-import-link" href={sectionHref("add_contact", { query: { import: "contacts" } })}>{t("addContact.importInstead")}</a>
            )}
            </div>
            <p className="sc-addcontactpage or">{t("addContact.or")}</p>
            <div className="sc-addcontactpage manual-entry">
              <button
                type="button"
                aria-label={backToForm ? t("addContact.backToEditing") : t("addContact.a11yAddManually")}
                onClick={() => {
                  if (suppressClick.current) {
                    suppressClick.current = false;
                    return;
                  }
                  openFromSheet();
                }}
                onPointerDown={flowDown}
                onPointerMove={flowMove}
                onPointerUp={(event) => flowUp(event)}
                onPointerCancel={(event) => flowUp(event, true)}
                className="sc-addcontactpage"
              >
                {backToForm ? (
                  <strong className="sc-addcontactpage">{t("addContact.backToEditing")}</strong>
                ) : (
                  <>
                    <span className="sc-addcontactpage phone-title">{t("addContact.swipeUp")}</span>
                    <span className="sc-addcontactpage desktop-title">{t("addContact.click")}</span>
                    <strong className="sc-addcontactpage">{t("addContact.toEnterContact")}</strong>
                  </>
                )}
              </button>
            </div>
          </section>
  );

  return (
    <div className="sc-addcontactpage add-page">
      {inSheet ? null : peopleBehind ? <aside aria-label={t("common.people")} className="sc-addcontactpage contact-people contact-people-live">
        {peopleBehind}
      </aside> : <aside aria-label={REAL_BACKEND ? t("addContact.yourPeople") : t("addContact.peopleNearby")} className="sc-addcontactpage contact-people">
        <h2 className="sc-addcontactpage">
          {REAL_BACKEND ? t("addContact.yourPeople") : <Lines text={t("addContact.peopleNearbyIn", { city: peopleCity })} />}
        </h2>
        <div className="sc-addcontactpage contact-people-grid">
          {asidePeople.map((person) => (
            <div key={person.id} data-person-id={person.id} className="sc-addcontactpage">
              <ProfileCard
                person={person}
                onOpen={() =>
                  goto(
                    person.id.startsWith(CONTACT_PREFIX)
                      ? sectionHref("people", { preservePanel: false, query: { panel: `contact:${person.id.slice(CONTACT_PREFIX.length)}`, edit: null } })
                      : sectionHref("people", { query: { person: person.id, panel: `profile:${person.id}`, edit: null } }),
                  )
                }
              />
            </div>
          ))}
        </div>
      </aside>}
      <div data-testid="contact-desktop-panel" className="sc-addcontactpage contact-panel">
        <div className="sc-addcontactpage task-back-bar">
          <button type="button" onClick={back.onClick} aria-label={back.label} className="sc-addcontactpage task-back">
            <Icon name="profileBack" />
            {back.text}
          </button>
        </div>
        <div
          key={mode === "requested" && candidate ? "requested" : "flow"}
          ref={flowNode}
          className="sc-addcontactpage add-view"
          data-transitioning={transitioning || undefined}
        >
        {mode === "requested" && candidate ? requestedView : <>
        {(mode === "scan" || transitioning) ? scannerView : null}
        {(mode === "form" || transitioning) && draft ? (
          <div className="sc-addcontactpage form-layer">
            {/* Pull the top of the form down to go back to the scanner. */}
            {!editing ? <div aria-hidden="true" className="sc-addcontactpage form-pull"
              onPointerDown={flowDown} onPointerMove={flowMove} onPointerUp={(event) => flowUp(event)} onPointerCancel={(event) => flowUp(event, true)} /> : null}
          <ContactForm
            draft={draft}
            onChange={(update) => setDraft((current) => (current ? update(current) : current))}
            editing={!!editing}
            contactId={editing?.id}
            onScanSocialHub={connections ? formToScan : undefined}
            focusName={focusName}
            onAddPlatform={addPlatform}
            onSave={save}
            submitLabel={pendingConnect ? t("addContact.saveAndSend") : undefined}
            autoLocate={!!pendingConnect || !!accepted}
            onCancel={cancelForm}
            notice={
              message ? message : duplicate ? (
                <>
                  {t("addContact.alreadySavedAs", { name: contactDisplayName(duplicate) })}{" "}
                  <button
                    type="button"
                    onClick={() => goto(sectionHref("people", { preservePanel: false, query: { panel: `contact:${duplicate.id}`, edit: null } }))}
                  >
                    {t("addContact.openContact", { name: contactDisplayName(duplicate) })}
                  </button>
                </>
              ) : undefined
            }
          />
          </div>
        ) : null}
        </>}
        </div>
      </div>
    </div>
  );

}
