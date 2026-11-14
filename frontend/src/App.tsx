import {
  Component,
  lazy,
  Suspense,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import AppShell from "#lib/components/AppShell";
import PeoplePage from "#lib/pages/PeoplePage";
import PostsPage from "#lib/pages/PostsPage";
import EventsPage from "#lib/pages/EventsPage";
import SpacesPage from "#lib/pages/SpacesPage";
import ChatsPage from "#lib/pages/ChatsPage";
import AddContactPage from "#lib/pages/AddContactPage";
import ProfilePage from "#lib/pages/ProfilePage";
import { currentSection, sectionFromPath, sectionHref } from "#lib/navigation";
import { sectionDirection, reducedMotion } from "#lib/motion";
import { initAppearance, syncAppearanceUrl } from "#lib/appearance";
import { paletteFrom } from "#lib/palettes";
import { ui } from "#lib/demo";
import { useStore } from "#lib/store";
import { goto, installNavigation, usePage } from "#lib/router";
import type { Section } from "#lib/types";
import "./App.css";
const Preview = lazy(() => import("./Preview"));
const PreviewLibrary = lazy(() => import("./PreviewLibrary"));
const Artboards = lazy(() => import("./Artboards"));

class RenderBoundary extends Component<
  { children: ReactNode },
  { error: string }
> {
  state = { error: "" };
  static getDerivedStateFromError(error: Error) {
    return { error: error.message };
  }
  render() {
    return this.state.error ? (
      <p role="alert">Render Error: {this.state.error}</p>
    ) : (
      this.props.children
    );
  }
}
function Screen({ section }: { section: Section }) {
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
      return <AddContactPage />;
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
      previous: reducedMotion() ? undefined : transition.section,
      direction:
        sectionDirection(transition.section, section) || transition.direction,
    });
  useLayoutEffect(() => {
    if (!transition.previous || reducedMotion()) return;
    const timing = { duration: 180, easing: "cubic-bezier(.215,.61,.355,1)" };
    const arrival = entering.current?.animate(
      [
        { opacity: 0, transform: `translateX(${transition.direction * 28}px)` },
        { opacity: 1, transform: "translateX(0)" },
      ],
      timing,
    );
    const departure = leaving.current?.animate(
      [
        { opacity: 1, transform: "translateX(0)" },
        {
          opacity: 0,
          transform: `translateX(${-transition.direction * 28}px)`,
        },
      ],
      { ...timing, fill: "forwards" },
    );
    let cancelled = false;
    void Promise.all([arrival?.finished, departure?.finished]).then(
      () => {
        if (!cancelled)
          setTransition((current) => ({ ...current, previous: undefined }));
      },
      () => { /* A newer navigation cancels the previous transition. */ },
    );
    return () => {
      cancelled = true;
      arrival?.cancel();
      departure?.cancel();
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
  useStore();
  const page = usePage(),
    href = page.url.href;
  const legacy = sectionFromPath(page.url.pathname),
    section = legacy ?? currentSection(page.url.hash);
  useEffect(installNavigation, []);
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
  useEffect(() => {
    if (!page.url.pathname.startsWith("/dev/"))
      document.title = `${section[0].toUpperCase() + section.slice(1).replace("_", " ")} · MySocialHub demo`;
  }, [section, page.url.pathname]);
  let content: ReactNode;
  if (page.url.pathname === "/dev/artboards") content = <Artboards />;
  else if (/^\/dev\/preview\/?$/.test(page.url.pathname))
    content = <PreviewLibrary />;
  else if (page.url.pathname.startsWith("/dev/preview/")) content = <Preview />;
  else
    content = (
      <AppShell section={section}>
        <AnimatedSections section={section} />
      </AppShell>
    );
  return (
    <RenderBoundary>
      <Suspense fallback={<span className="loading">Loading preview…</span>}>
        {content}
      </Suspense>
    </RenderBoundary>
  );
}
