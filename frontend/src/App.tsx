import BottomSheet from "#lib/components/BottomSheet";
import AppLockScreen from "#lib/components/AppLockScreen";
import { startAppLock } from "#lib/app-lock";
import {
  lazy,
  Suspense,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import AppShell from "#lib/components/AppShell";
import HomePage from "#lib/pages/HomePage";
import PeoplePage from "#lib/pages/PeoplePage";
import GuestBrowse from "#lib/pages/GuestBrowse";
import { useGuestAccount } from "#lib/backend/guest";
import { connectionScan } from "#lib/connection-scan";
import PostsPage from "#lib/pages/PostsPage";
import EventsPage from "#lib/pages/EventsPage";
import SpacesPage from "#lib/pages/SpacesPage";
import ChatsPage from "#lib/pages/ChatsPage";
import ContactRecovery from "#lib/components/ContactRecovery";
import { HostRequestsHost } from "#lib/components/HostRequests";
import IncomingShareHost from "#lib/components/IncomingShareHost";
import SignalImportPage from "#lib/pages/SignalImportPage";
import AddContactPage from "#lib/pages/AddContactPage";
import ProfilePage from "#lib/pages/ProfilePage";
import { sectionForUrl, sectionFromPath, sectionHref } from "#lib/navigation";
import { easeInOut, fadeDuration, pageDuration, peekMotionHint, sectionDirection, sectionDuration, sectionShift, reducedMotion } from "#lib/motion";
import { animateMatchingCards } from "#lib/layout-motion";
import { initAppearance, syncAppearanceUrl } from "#lib/appearance";
import { paletteFrom } from "#lib/palettes";
import { notify, recoverLocalContacts, ui } from "#lib/demo";
import { useStore } from "#lib/store";
import { goto, installNavigation, usePage } from "#lib/router";
import type { Section } from "#lib/types";
import { REAL_BACKEND } from "#lib/backend/mode";
import { AccountGate as RealAccountGate } from "socialhub-real-entry";
import { LegalPage, LEGAL_TITLE, legalDocFromPath } from "#lib/legal/LegalDocument";
import { RemovalRequestPage } from "#lib/components/RemovalRequestForm";
import { REMOVAL_REQUEST_PATH } from "#lib/report-reasons";
import { closeHowItWorks, howItWorksOpen } from "#lib/how-it-works";
import { closeLearnMore, isLearnMorePath, learnMoreOpen } from "#lib/learn-more";
import { backend } from "#lib/backend";
import { t, useLanguage } from "#lib/i18n";
import "./App.css";
const removalPage = (pathname: string) => pathname.replace(/\/$/, "") === REMOVAL_REQUEST_PATH;
const Preview = lazy(() => import("./Preview"));
const PreviewLibrary = lazy(() => import("./PreviewLibrary"));
const Artboards = lazy(() => import("./Artboards"));
const LearnMorePage = lazy(() => import("#lib/components/LearnMorePage"));
const HowItWorks = lazy(() => import("#lib/components/HowItWorks"));
// Real-backend test build only; `null` (and tree-shaken) in the public fixture demo.
const AccountGate = REAL_BACKEND ? RealAccountGate : null;

function Screen({ section }: { section: Section }) {
  const page = usePage();
  const guestAccount = useGuestAccount();
  // A scanned code opens over an empty page: no start page, and none of its pictures and requests, behind it.
  if (guestAccount && section === "people" && connectionScan.link && connectionScan.code) return null;
  if (section === "home") return <HomePage />;
  if (guestAccount && section !== "add_contact" && section !== "chats") return <GuestBrowse section={section} onSignup={() => guestAccount("signup")} />;
  switch (section) {
    case "people":
      return <PeoplePage inShell />;
    case "posts":
      return <PostsPage />;
    case "events":
      return <EventsPage inShell />;
    case "spaces":
      return <SpacesPage inShell />;
    case "chats":
      return <ChatsPage inShell />;
    case "add_contact":
      if (!REAL_BACKEND && page.url.searchParams.get("recover") === "contacts") {
        return <div className="signal-import-shell"><ContactRecovery onRecover={recoverLocalContacts}
          onClose={() => goto(sectionHref("people", { query: { recover: null } }))} /></div>;
      }
      return ["contacts", "signal", "telegram"].includes(page.url.searchParams.get("import") ?? "")
        ? <SignalImportPage url={page.url} />
        : <AddContactPage inSheet />;
    case "profile":
      return <ProfilePage />;
  }
}
function AnimatedSections({ section }: { section: Section }) {
  const [transition, setTransition] = useState<{
    section: Section;
    previous?: Section;
    direction: number;
  }>({ section, direction: 1 });
  const entering = useRef<HTMLDivElement>(null),
    leaving = useRef<HTMLDivElement>(null);
  if (transition.section !== section)
    setTransition({
      section,
      previous: transition.section,
      direction:
        sectionDirection(transition.section, section) || transition.direction,
    });
  useLayoutEffect(() => {
    if (!transition.previous) return;
    const arriving = entering.current, departing = leaving.current;
    if (!arriving || !departing) return;
    const desktop = matchMedia("(min-width:900px)").matches;
    const page = { duration: pageDuration, easing: easeInOut };
    const hold = (element: Element) =>
      element.animate([{ opacity: 1 }, { opacity: 1 }], { ...page, fill: "forwards" });
    const fade = (element: Element, show: boolean, duration = pageDuration) =>
      element.animate(show ? [{ opacity: 0 }, { opacity: 1 }] : [{ opacity: 1 }, { opacity: 0 }], {
        duration,
        easing: easeInOut,
        fill: show ? "none" : "forwards",
      });
    // The add-contact surface is a fixed overlay: animate the overlay itself, never a transformed ancestor.
    const surface = (root: Element) => root.querySelector<HTMLElement>(desktop ? ".contact-panel" : ".add-page");
    const offscreen = (element: HTMLElement) => `${Math.ceil(innerWidth - element.getBoundingClientRect().left)}px`;
    const animations: (Animation | undefined)[] = [];
    if (reducedMotion()) {
      animations.push(fade(arriving, true, fadeDuration), fade(departing, false, fadeDuration));
    } else if (transition.section === "add_contact" && surface(arriving)) {
      const panel = surface(arriving)!;
      animations.push(panel.animate([{ transform: `translateX(${offscreen(panel)})` }, { transform: "translateX(0)" }], page));
      if (desktop) {
        // The same layout transition as opening a profile: the People cards move and
        // shrink into the add-contact column while the panel slides in.
        const aside = arriving.querySelector(".contact-people");
        const moved = aside ? animateMatchingCards(departing, aside) : [];
        animations.push(...moved, fade(departing, false, moved.length ? 1 : pageDuration));
      } else animations.push(hold(departing));
    } else if (transition.previous === "add_contact" && surface(departing)) {
      const panel = surface(departing)!;
      if (peekMotionHint() === "crossfade") {
        // Save → saved profile: the profile pane fades in over the form (phones) or beside the list.
        animations.push(desktop ? fade(departing, false) : hold(departing));
        if (desktop) animations.push(fade(arriving, true));
      } else {
        animations.push(panel.animate([{ transform: "translateX(0)" }, { transform: `translateX(${offscreen(panel)})` }], { ...page, fill: "forwards" }));
        if (desktop) {
          // Reverse: the column's cards grow back into the full People grid.
          const aside = departing.querySelector<HTMLElement>(".contact-people");
          const moved = aside ? animateMatchingCards(aside, arriving) : [];
          if (aside) animations.push(fade(aside, false, moved.length ? 1 : pageDuration));
          animations.push(...moved);
          if (!moved.length) animations.push(fade(arriving, true));
        }
      }
    } else {
      const timing = { duration: sectionDuration, easing: easeInOut };
      animations.push(
        arriving.animate(
          [
            { opacity: 0, transform: `translateX(${transition.direction * sectionShift}px)` },
            { opacity: 1, transform: "translateX(0)" },
          ],
          timing,
        ),
        departing.animate(
          [
            { opacity: 1, transform: "translateX(0)" },
            { opacity: 0, transform: `translateX(${-transition.direction * sectionShift}px)` },
          ],
          { ...timing, fill: "forwards" },
        ),
      );
    }
    let cancelled = false;
    void Promise.all(animations.map((animation) => animation?.finished)).then(
      () => {
        if (!cancelled)
          setTransition((current) => ({ ...current, previous: undefined }));
      },
      () => { /* A newer navigation cancels the previous transition. */ },
    );
    return () => {
      cancelled = true;
      for (const animation of animations) animation?.cancel();
    };
  }, [transition.section, transition.previous, transition.direction]);
  return (
    <div
      className="section-stack"
      data-section={section}
      data-direction={transition.direction}
    >
      {transition.previous && (
        <div
          key={transition.previous}
          className="section-content departing"
          data-overlay={transition.previous === "add_contact" || undefined}
          aria-hidden="true"
          ref={leaving}
        >
          <Screen section={transition.previous} />
        </div>
      )}
      <div key={transition.section} className="section-content" ref={entering}>
        <Screen section={transition.section} />
      </div>
    </div>
  );
}
export default function App() {
  const uiLanguage = useLanguage();
  useStore();
  const page = usePage(),
    href = page.url.href;
  const legacy = sectionFromPath(page.url.pathname),
    section = sectionForUrl(page.url);
  useEffect(installNavigation, []);
  useEffect(() => {
    startAppLock();
    // Signed out from another device (docs/specs/account-security.md): say why this browser is empty.
    const url = new URL(location.href);
    if (url.searchParams.get("signed-out") === "elsewhere") {
      url.searchParams.delete("signed-out");
      history.replaceState(history.state, "", url);
      notify(t("privacy.signedOutRemotelyNotice"));
    }
  }, []);
  useEffect(
    () => initAppearance(new URL(location.href).searchParams.get("theme")),
    [],
  );
  useLayoutEffect(() => {
    const url = new URL(href),
      requested = url.searchParams.get("palette");
    if (requested) ui.palette = paletteFrom(requested);
    else {
      try {
        ui.palette = paletteFrom(localStorage.getItem("socialhub-palette"));
      } catch {
        /* Keep the selected palette. */
      }
    }
    document.documentElement.dataset.palette = ui.palette;
    syncAppearanceUrl(url.searchParams.get("theme"));
    try {
      localStorage.setItem("socialhub-palette", ui.palette);
    } catch {
      /* Current presentation remains usable. */
    }
    if (legacy)
      void goto(sectionHref(legacy, { url }), { replace: true, reset: false });
  }, [href, legacy]);
  // Old /learn-more links open the layer over the app's start instead of replacing it.
  useEffect(() => {
    if (isLearnMorePath(page.url.pathname)) void goto("/?about=1", { replace: true, reset: false });
  }, [page.url.pathname]);
  useEffect(() => {
    const legal = legalDocFromPath(page.url.pathname);
    if (legal) document.title = `${LEGAL_TITLE[legal]} · MySocialHub demo`;
    else if (removalPage(page.url.pathname)) document.title = `${t("settings.groupRemoval")} · MySocialHub demo`; // i18n-ignore: product name
    else if (!page.url.pathname.startsWith("/dev/"))
      document.title = `${section === "add_contact" ? t("shell.sectionAddContact") : t(`common.${section}`)} · MySocialHub demo`;
  }, [section, page.url.pathname, uiLanguage]);
  let content: ReactNode;
  const legalDoc = legalDocFromPath(page.url.pathname);
  // A post shared by link opens in the Posts feed (lib/shared-visit.ts); the address is already /#posts.
  const removal = removalPage(page.url.pathname);
  if (legalDoc) content = <LegalPage doc={legalDoc} />;
  // Removal requests (DSA Art. 16) are open to anyone: no account gate.
  else if (removal) content = <RemovalRequestPage submit={(request) => backend().removalRequest(request)} />;
  else if (page.url.pathname === "/dev/artboards") content = <Artboards />;
  else if (/^\/dev\/preview\/?$/.test(page.url.pathname))
    content = <PreviewLibrary />;
  else if (page.url.pathname.startsWith("/dev/preview/")) content = <Preview />;
  else {
    const contactSheetOpen = section === "add_contact";
    const shellSection = contactSheetOpen ? "people" : section;
    content = (
      <>
        <AppShell section={shellSection} obscured={contactSheetOpen}>
          <AnimatedSections section={shellSection} />
        </AppShell>
        {contactSheetOpen && <BottomSheet aria-label={t("shell.sectionAddContact")} className="add-contact-sheet"
          onClose={() => {
            const edit = page.url.searchParams.get("edit");
            void goto(sectionHref("people", { preservePanel: false, query: { panel: edit ? `contact:${edit}` : null } }));
            if (!edit) requestAnimationFrame(() => document.querySelector<HTMLElement>(".add-fab")?.focus({ preventScroll: true }));
          }}>
          <Screen section="add_contact" />
        </BottomSheet>}
        {/* Shared from another app to the installed web app (docs/specs/share-extension.md). */}
        <IncomingShareHost />
        <HostRequestsHost />
      </>
    );
  }
  // Learn more (docs/specs/learn-more.md): a layer over whatever is open (`?about=1`), inside the
  // account gate so guests can sign up from it; the app stays mounted, so closing returns to the
  // same spot. It never opens by itself.
  if (learnMoreOpen(page.url) && !page.url.pathname.startsWith("/dev/"))
    content = <>{content}<Suspense fallback={null}><LearnMorePage onClose={closeLearnMore} /></Suspense></>;
  if (howItWorksOpen(page.url) && !page.url.pathname.startsWith("/dev/"))
    content = <>{content}<Suspense fallback={null}><HowItWorks onClose={closeHowItWorks} /></Suspense></>;
  if (AccountGate && !page.url.pathname.startsWith("/dev/") && !legalDoc && !removal) content = <AccountGate>{content}</AccountGate>;
  const lockable = !page.url.pathname.startsWith("/dev/") && !legalDoc;
  return (
    <Suspense fallback={<span className="loading">{t("shell.loadingPreview")}</span>}>
      {content}
      {lockable ? <AppLockScreen /> : null}
    </Suspense>
  );
}
