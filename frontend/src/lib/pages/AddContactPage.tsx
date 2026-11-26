import QRCode from "qrcode";
import { Fragment, useCallback, useEffect, useLayoutEffect, useRef, useState, type FormEvent, type PointerEvent, type ReactNode } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { easeInOut, easeOut, fadeDuration, freezeClone, motionSettled, pageDuration, reducedMotion, setMotionHint, smallDuration } from "#lib/motion";
import { useStore } from "#lib/store";
import "./AddContactPage.css";
import Icon from "#lib/components/Icon";
import ContactForm from "#lib/components/ContactForm";
import ProfileCard from "#lib/components/ProfileCard";
import PlatformIcon from "#lib/components/PlatformIcon";
import { sectionHref } from "#lib/navigation";
import { goto, usePage } from "#lib/router";
import { circleContext } from "#lib/circles";
import { contactPerson, contactsInCity, CONTACT_PREFIX } from "#lib/contact-cards";
import { personCardOrder } from "#lib/layout-motion";
import { populationPeople } from "#lib/population-state";
import { demoSettings } from "#lib/demo-settings";
import { classifyContactInput } from "#lib/contact-input";
import { parseContactLink, platformInfo, sameAccount, typedAccount, type ParsedContactLink, type TypedPlatform } from "#lib/contact-links";
import { cameraMessages, cameraProblem, loadQrDecoder, openRearCamera, scanVideo, type CameraProblem } from "#lib/qr-scanner";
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

interface Props {
  initialView?: "scan" | "manual" | "add-platform";
  /** Open the camera when the scanner shows (previews pass false). */
  camera?: boolean;
  peopleBehind?: ReactNode;
}

type Mode = "scan" | "form" | "confirm" | "requested";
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

export default function AddContactPage({ initialView = "scan", camera = true, peopleBehind }: Props) {
  useStore();
  const page = usePage();
  const editId = page.url.searchParams.get("edit") ?? undefined;
  const editing = editId ? demo.contacts.find((contact) => contact.id === editId) : undefined;
  const [mode, setMode] = useState<Mode>(editing || initialView !== "scan" ? "form" : "scan");
  const [draft, setDraft] = useState<ContactDraft | null>(() =>
    editing ? draftFromContact(editing) : initialView !== "scan" ? emptyDraft() : null,
  );
  const [scanPlatform, setScanPlatform] = useState<TypedPlatform | null>(null);
  const [focusName, setFocusName] = useState(false);
  const connections = backend().connectionCodes;
  const canSearch = !REAL_BACKEND || (backend().canSearchPeople?.() ?? false);
  const [matches, setMatches] = useState<Person[]>([]);
  const [showQR, setShowQR] = useState(false);
  const [qr, setQR] = useState("");
  const [requests, setRequests] = useState<{ id: string; name: string }[]>([]);
  const [accepting, setAccepting] = useState(false);
  const scanning = useRef(false);
  const [query, setQuery] = useState("");
  const [entryError, setEntryError] = useState("");
  const [message, setMessage] = useState("");
  const [candidate, setCandidate] = useState<Person | null>(null);
  const [cameraState, setCameraState] = useState<CameraState>({ status: "idle" });
  const [cameraAttempt, setCameraAttempt] = useState(0);
  // Desktop: the scan area starts minimized (no camera request until it is clicked).
  const [scanOpen, setScanOpen] = useState(() => !scannerStartsMinimized());
  const videoRef = useRef<HTMLVideoElement>(null);
  const cameraAreaRef = useRef<HTMLDivElement>(null);
  const searchRef = useRef<HTMLInputElement>(null);
  const expandFrom = useRef<DOMRect | null>(null);
  const view = useViewMotion();
  const drag = useRef<{ id: number; y: number; dy: number; moved: boolean; lastY: number; lastT: number; velocity: number } | null>(null);
  const suppressClick = useRef(false);
  const draftRef = useRef(draft);
  draftRef.current = draft;

  useEffect(() => {
    if (initialView === "add-platform" && !editing) setScanPlatform("instagram");
    if (initialView === "add-platform") setMode("scan");
  }, []);

  // Editing another contact through the URL replaces the draft.
  useEffect(() => {
    if (!editId) return;
    const contact = demo.contacts.find((item) => item.id === editId);
    if (contact) {
      setDraft(draftFromContact(contact));
      setMode("form");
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

  useEffect(() => {
    if (!showQR || !connections) return;
    let active = true;
    let expiry: ReturnType<typeof setTimeout>;
    let polling = false;
    const refreshQR = async () => {
      try {
        const { token, refresh_in_ms } = await connections.create();
        const image = await QRCode.toDataURL(token);
        if (!active) return;
        setQR(image);
        expiry = setTimeout(refreshQR, Math.max(1000, refresh_in_ms));
      } catch {
        if (active) {
          setQR("");
          setMessage("Couldn’t show your QR code. Close it and try again.");
        }
      }
    };
    const refreshRequests = async () => {
      if (polling || !active) return;
      polling = true;
      try {
        const rows = await connections.requests();
        if (active) setRequests(rows);
      } catch { /* Retry while the QR is open. */ }
      finally { polling = false; }
    };
    void refreshQR();
    void refreshRequests();
    const poll = setInterval(refreshRequests, 2500);
    return () => { active = false; clearInterval(poll); clearTimeout(expiry); };
  }, [showQR, connections]);

  const peopleCity = circleContext(demo.me).city;
  const asideContacts = REAL_BACKEND ? demo.contacts : contactsInCity(demo.contacts, peopleCity);
  const contactPeople = REAL_BACKEND ? demo.people.filter((person) => person.id.startsWith("acct:")) : demo.people;
  // The column keeps the People grid's order (read once, as the grid is still on screen
  // when this page first renders), so each card moves to its new place without reshuffling.
  const [peopleOrder] = useState(() => (typeof document === "undefined" ? [] : personCardOrder()));
  const asidePeople = peopleBehind ? [] : (() => {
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
      setMessage(`This ${platformInfo[parsed.platform].name} account is already linked.`);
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
    setMode("form");
    navigator.vibrate?.(30);
    return true;
  }

  function select(person: Person) {
    view.next.current = { enter: "right", exit: "stay" };
    setCandidate(person);
    setMode("confirm");
    setMessage("");
  }

  /** Decoded QR text: a SocialHub profile opens the connection request, anything else links an account. */
  function scanned(text: string) {
    if (REAL_BACKEND && !scanPlatform && connections && /^v1\.[a-zA-Z0-9_-]+\.\d+\.[a-f0-9]{64}\.[a-zA-Z0-9_-]{43}$/.test(text)) {
      if (scanning.current) return false;
      scanning.current = true;
      const current = draftRef.current ?? emptyDraft();
      setShowQR(false);
      void connections.scan(text).then(({ id, name, pending }) => {
        const accounts = current.accounts.filter(({ kind }) => kind !== "socialhub-peer");
        setDraft({ ...current, name: current.name || name, accounts: [...accounts,
          { id: crypto.randomUUID(), platform: "text", kind: "socialhub-peer", raw: id, href: null,
            label: "SocialHub connection", via: "camera", addedAt: new Date().toISOString() }] });
        view.next.current = { enter: "right", exit: "stay" };
        setMode("form");
        setMessage(pending ? "Connection request sent. You can chat after they accept." : "");
      }).catch(() => {
        setMessage("Couldn’t connect from that QR code. Ask them to show a fresh one.");
        setCameraAttempt((attempt) => attempt + 1);
      }).finally(() => { scanning.current = false; });
      return true;
    }
    const person = !REAL_BACKEND && socialHubPerson(text, contactPeople, window.location.origin);
    if (person) {
      select(person);
      return true;
    }
    const parsed = parseContactLink(text);
    return parsed ? accept(parsed, "camera") : false;
  }
  const scannedRef = useRef(scanned);
  scannedRef.current = scanned;

  // Camera: requested only while the scanner shows, released when it closes or a code is read.
  useEffect(() => {
    if (mode !== "scan" || !camera || !scanOpen || showQR) return;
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
  }, [mode, camera, cameraAttempt, scanOpen, showQR]);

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
    if ("error" in parsed) setEntryError(parsed.error);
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
    else if (input.kind === "handle" || input.kind === "phone") setEntryError("Choose the app this username or number belongs to.");
  }

  /** Open the form rising from the sheet's current position (`released` after a drag). */
  function openFromSheet(sheet: HTMLElement, released: boolean) {
    const panel = sheet.closest(".add-view") ?? sheet.parentElement!;
    view.next.current = {
      enter: { up: sheet.getBoundingClientRect().top - panel.getBoundingClientRect().top, drag: released },
      exit: "stay",
    };
    openForm();
  }

  function sheetDown(event: PointerEvent<HTMLButtonElement>) {
    if (event.button !== 0) return;
    suppressClick.current = false;
    drag.current = { id: event.pointerId, y: event.clientY, dy: 0, moved: false, lastY: event.clientY, lastT: event.timeStamp, velocity: 0 };
    event.currentTarget.setPointerCapture?.(event.pointerId);
  }
  function sheetMove(event: PointerEvent<HTMLButtonElement>) {
    const current = drag.current;
    if (!current || current.id !== event.pointerId) return;
    const sheet = event.currentTarget.parentElement as HTMLElement;
    const dy = Math.min(0, event.clientY - current.y);
    if (!current.moved && dy > -6) return;
    current.moved = true;
    // Follow the finger, up to the top of the panel.
    const limit = sheet.getBoundingClientRect().top - current.dy - (sheet.closest(".add-view")?.getBoundingClientRect().top ?? 0);
    current.dy = Math.max(dy, -limit);
    const elapsed = Math.max(1, event.timeStamp - current.lastT);
    current.velocity = (event.clientY - current.lastY) / elapsed;
    current.lastY = event.clientY;
    current.lastT = event.timeStamp;
    sheet.style.translate = `0 ${current.dy}px`;
  }
  function sheetUp(event: PointerEvent<HTMLButtonElement>, cancelled = false) {
    const current = drag.current;
    drag.current = null;
    if (!current?.moved) return;
    const sheet = event.currentTarget.parentElement as HTMLElement;
    if (!cancelled && (current.dy < -72 || current.velocity < -0.45)) {
      openFromSheet(sheet, true);
      return;
    }
    // The sheet stays: swallow the click that follows this drag.
    suppressClick.current = true;
    sheet.animate([{ translate: `0 ${current.dy}px` }, { translate: "0 0" }], { duration: smallDuration, easing: easeOut });
    sheet.style.translate = "";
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
    setMode("form");
  }

  function addPlatform(platform: TypedPlatform) {
    view.next.current = { enter: "right", exit: "stay" };
    setScanPlatform(platform);
    setQuery("");
    setEntryError("");
    setMessage("");
    setMode("scan");
  }

  async function save() {
    const current = draftRef.current;
    if (!current) return;
    const data = backend();
    let contact;
    try {
      contact = await data.contacts.save(current, editing?.id);
    } catch (error) {
      notify(`Couldn’t save this contact (${(error as Error).message}).`);
      return;
    }
    notify(editing ? `Contact updated ${data.savedWhere}.` : `Contact saved ${data.savedWhere}.`);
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

  function backToScan() {
    view.next.current = { enter: "none", exit: "right" };
    setMode("scan");
    setCandidate(null);
  }

  /** Breadcrumb "< Add contact": back to the scan screen, keeping the form state. */
  function formToScan() {
    view.next.current = { enter: "none", exit: "down" };
    setScanPlatform(null);
    setFocusName(false);
    setMessage("");
    setMode("scan");
  }

  /** Breadcrumb while scanning another platform: back to the form (reverse of the slide-in). */
  function platformScanToForm() {
    view.next.current = { enter: "none", exit: "right" };
    setScanPlatform(null);
    setQuery("");
    setEntryError("");
    setMessage("");
    setFocusName(false);
    setMode("form");
  }

  function confirmRequest() {
    if (!candidate) return;
    const remote = backend().requestConnection;
    if (remote) {
      void remote(candidate.id).then(() => {
        view.next.current = { enter: "fade", exit: "fade" };
        setMode("requested");
        notify("Connection request sent.");
      }, (error: Error) => notify(error.message));
      return;
    }
    demo.meetingRequests[candidate.id] = "Opened from a SocialHub QR or username search";
    saveDemo();
    view.next.current = { enter: "fade", exit: "fade" };
    setMode("requested");
    notify("Connection request sent in this demo.");
  }

  const duplicate = draft
    ? demo.contacts.find(
        (contact) =>
          contact.id !== editing?.id &&
          contact.accounts?.some((saved) => draft.accounts.some((account) => sameAccount(saved, account))),
      )
    : undefined;
  const platformName = scanPlatform ? platformInfo[scanPlatform].name : "";
  const backToForm = !!draft;
  const peopleHref = sectionHref("people", { preservePanel: false, query: { edit: null } });
  /**
   * Task mode (creating something): no global top bar, "Close" at the top right, and a
   * small sticky "Back" at the top left only for steps inside the flow.
   */
  const back: { label: string; onClick: () => void } | null =
    mode === "form" && draft && !editing
      ? { label: "Back to scanner", onClick: formToScan }
      : mode === "scan" && scanPlatform && draft
        ? { label: "Back to the contact form", onClick: platformScanToForm }
        : null;

  return (
    <div className="sc-addcontactpage add-page">
      {peopleBehind ? <aside aria-label="People" className="sc-addcontactpage contact-people contact-people-live">
        {peopleBehind}
      </aside> : <aside aria-label={REAL_BACKEND ? "Your people" : "People nearby"} className="sc-addcontactpage contact-people">
        <h2 className="sc-addcontactpage">
          {REAL_BACKEND ? "Your people" : <>People nearby<br />in {peopleCity}</>}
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
          {back ? (
            <button type="button" onClick={back.onClick} aria-label={back.label} className="sc-addcontactpage task-back">
              <Icon name="profileBack" />
              Back
            </button>
          ) : null}
        </div>
        <div
          key={mode === "form" && draft ? "form" : (mode === "confirm" || mode === "requested") && candidate ? mode : "scan"}
          ref={view.ref}
          className="sc-addcontactpage add-view"
        >
        {mode === "form" && draft ? (
          <ContactForm
            draft={draft}
            onChange={(update) => setDraft((current) => (current ? update(current) : current))}
            editing={!!editing}
            onScanSocialHub={connections ? formToScan : undefined}
            focusName={focusName}
            onAddPlatform={addPlatform}
            onSave={save}
            onCancel={cancelForm}
            notice={
              message ? message : duplicate ? (
                <>
                  Already saved as {contactDisplayName(duplicate)}.{" "}
                  <button
                    type="button"
                    onClick={() => goto(sectionHref("people", { preservePanel: false, query: { panel: `contact:${duplicate.id}`, edit: null } }))}
                  >
                    Open {contactDisplayName(duplicate)}
                  </button>
                </>
              ) : undefined
            }
          />
        ) : mode === "confirm" && candidate ? (
          <section aria-labelledby="confirm-title" className="sc-addcontactpage confirmation">
            <button type="button" onClick={backToScan} className="sc-addcontactpage back">
              ← Back to scan
            </button>
            <span className="sc-addcontactpage eyebrow">A FAMILIAR FACE?</span>
            <img src={avatarSrc(candidate)} alt={candidate.name} className="sc-addcontactpage person-image" />
            <h1 id="confirm-title" className="sc-addcontactpage">
              You found {candidate.name.split(" ")[0]}.
            </h1>
            <p className="sc-addcontactpage handle">
              @{candidate.handle} · {candidate.location}
            </p>
            <p className="sc-addcontactpage tagline">{candidate.tagline}</p>
            <div className="sc-addcontactpage consent-note">
              <h2 className="sc-addcontactpage">Make the connection yours.</h2>
              <p className="sc-addcontactpage">
                A scan only opens a profile. Send a request if you’d like to connect in this browser demo. They must accept
                before personal details are shared. No private contact details are shared.
              </p>
            </div>
            <button type="button" onClick={confirmRequest} className="sc-addcontactpage primary-action">
              Send connection request <span aria-hidden="true">↗</span>
            </button>
            <button type="button" onClick={backToScan} className="sc-addcontactpage secondary-action">
              Not now
            </button>
            <a href={sectionHref("people", { query: { person: candidate.id, panel: `profile:${candidate.id}`, edit: null } })} className="sc-addcontactpage view-link">
              View SocialHub profile
            </a>
          </section>
        ) : mode === "requested" && candidate ? (
          <section aria-labelledby="saved-title" className="sc-addcontactpage saved">
            <span aria-hidden="true" className="sc-addcontactpage success-mark">✓</span>
            <span className="sc-addcontactpage eyebrow">ONE MORE CONNECTION</span>
            <h1 id="saved-title" className="sc-addcontactpage">Connection request sent.</h1>
            <p className="sc-addcontactpage">
              Waiting for {candidate.name.split(" ")[0]} to accept. Personal details stay private until then.
            </p>
            <a href={sectionHref("people", { preservePanel: false, query: { edit: null } })} className="sc-addcontactpage primary-action">
              Back to people <span aria-hidden="true">↗</span>
            </a>
            <button type="button" onClick={() => { view.next.current = { enter: "fade", exit: "fade" }; setMode("scan"); setQuery(""); setCandidate(null); }} className="sc-addcontactpage secondary-action">
              Add another contact
            </button>
            {!REAL_BACKEND ? <small className="sc-addcontactpage">Demo only · Nothing was sent to a server.</small> : null}
          </section>
        ) : (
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
                  <span>Click to scan QR code</span>
                </button>
              ) : null}
              <video
                ref={videoRef}
                autoPlay
                playsInline
                muted
                aria-label="Live camera QR preview"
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
                      ? "Opening camera…"
                      : cameraState.status === "problem"
                        ? cameraState.problem === "decoder"
                          ? "The QR decoder couldn’t load. Try again."
                          : REAL_BACKEND && !canSearch && !scanPlatform
                            ? "The camera is unavailable. You can scan a QR from a photo below."
                            : cameraMessages[cameraState.problem]
                        : "Camera is off."}
                  </span>
                  {camera && cameraState.status === "problem" && !["insecure", "unsupported"].includes(cameraState.problem) ? (
                    <button type="button" className="sc-addcontactpage retry" onClick={() => setCameraAttempt((n) => n + 1)}>
                      Try camera again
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
            <a href={peopleHref} aria-label="Close add contact" className="sc-addcontactpage task-close">
              Close
            </a>
            <h1 id="scan-title" className="sc-addcontactpage">
              {REAL_BACKEND ? "Scan a QR code" : "Tap via NFC or scan QR code"}
            </h1>
            <div className="sc-addcontactpage scan-lower">
            <p className="sc-addcontactpage scan-instruction">
              {scanPlatform ? (
                <>
                  Scan the {platformName} QR code
                  <br />
                  or enter the {platformName} username
                </>
              ) : (
                <>
                  Scan the QR code from SocialHub
                  <br />
                  or another social app{canSearch ? ", or search below" : "."}
                </>
              )}
            </p>
            {connections && !scanPlatform ? <div className="contact-qr-tools">
              <label className="button outline">Scan QR from a photo<input type="file" accept="image/*" aria-label="Scan QR from a photo" className="sr-only" onChange={(event) => {
                const file = event.currentTarget.files?.[0];
                event.currentTarget.value = "";
                if (!file) return;
                void createImageBitmap(file).then(async (bitmap) => {
                  try {
                    const text = await (await loadQrDecoder()).decode(bitmap);
                    if (!text || !scannedRef.current(text)) setMessage("No supported QR code found in that photo.");
                  } finally { bitmap.close(); }
                }).catch(() => setMessage("Couldn’t read that photo."));
              }} /></label>
              <button type="button" className="button outline" onClick={() => { setQR(""); setMessage(""); setShowQR(!showQR); }}>{showQR ? "Hide my QR" : "Show my QR"}</button>
              {showQR ? <div className="contact-my-qr">
                {qr ? <img src={qr} alt="My SocialHub QR code" width="156" height="156" /> : !message ? <p role="status">Opening your QR…</p> : null}
                {requests.map(({ id, name }) => <button key={id} type="button" className="button outline" disabled={accepting} onClick={() => {
                  setAccepting(true);
                  void connections.accept(id).then(() => setRequests((rows) => rows.filter((row) => row.id !== id))).catch(() => setMessage("Couldn’t accept the request. Try again.")).finally(() => setAccepting(false));
                }}>Accept request from {name}</button>)}
              </div> : null}
            </div> : null}
            {message && connections ? <p role="status">{message}</p> : null}
            {scanPlatform || canSearch ? <form className="sc-addcontactpage search-area" onSubmit={submitEntry} noValidate>
              <label className="sc-addcontactpage">
                <span className="sc-addcontactpage sr-only">
                  {scanPlatform ? `Enter the ${platformName} username` : "Search SocialHub username"}
                </span>
                <input
                  ref={searchRef}
                  placeholder={scanPlatform ? `${platformName} username${scanPlatform === "whatsapp" ? " or number" : ""}` : "Search SocialHub username"}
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
                      Add {platformInfo[platformLink?.platform ?? scanPlatform].name}{" "}
                      {platformLink ? platformLink.label : query.trim().startsWith("@") || scanPlatform === "whatsapp" ? query.trim() : `@${query.trim()}`}
                    </span>
                  </button>
                ) : null}
                {input?.kind === "link" ? (
                  <button type="submit" className="sc-addcontactpage detected">
                    <PlatformIcon platform={input.parsed.platform} size={32} />
                    <span>
                      Add {platformInfo[input.parsed.platform].name} {input.parsed.label}
                    </span>
                  </button>
                ) : null}
                {input?.kind === "socialhub-link" ? (
                  <button type="button" className="sc-addcontactpage detected" onClick={() => select(input.person)}>
                    <img src={avatarSrc(input.person)} alt="" />
                    <span>Open {input.person.name} on SocialHub</span>
                  </button>
                ) : null}
                {input && (input.kind === "handle" || input.kind === "phone") ? (
                  <div className="sc-addcontactpage platform-choices" role="group" aria-label="Which app is this username or number for?">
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
                  <div aria-label="People search results" className="sc-addcontactpage results">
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
                  <p className="sc-addcontactpage no-results">No SocialHub people match. Enter a contact below.</p>
                ) : null}
              </div>
            </form> : null}
            {!REAL_BACKEND && !scanPlatform && !backToForm && !query && (
              <a className="scan-import-link" href={sectionHref("add_contact", { query: { import: "contacts" } })}>Import instead</a>
            )}
            </div>
            <p className="sc-addcontactpage or">Or</p>
            <div className="sc-addcontactpage manual-entry">
              <button
                type="button"
                aria-label={backToForm ? "Back to editing contact" : "Add a contact manually"}
                onClick={(event) => {
                  if (suppressClick.current) {
                    suppressClick.current = false;
                    return;
                  }
                  openFromSheet(event.currentTarget.parentElement as HTMLElement, false);
                }}
                onPointerDown={sheetDown}
                onPointerMove={sheetMove}
                onPointerUp={(event) => sheetUp(event)}
                onPointerCancel={(event) => sheetUp(event, true)}
                className="sc-addcontactpage"
              >
                {backToForm ? (
                  <strong className="sc-addcontactpage">Back to editing contact</strong>
                ) : (
                  <>
                    <span className="sc-addcontactpage phone-title">Swipe up</span>
                    <span className="sc-addcontactpage desktop-title">Click</span>
                    <strong className="sc-addcontactpage">to enter a contact</strong>
                  </>
                )}
              </button>
            </div>
          </section>
        )}
        </div>
      </div>
    </div>
  );
}
