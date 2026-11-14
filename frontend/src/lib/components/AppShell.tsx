import LayoutMotion from '#lib/LayoutMotion';
import {
  Fragment,
  useEffect,
  useLayoutEffect,
  useRef,
  type ReactNode,
  type FormEvent,
} from "react";
import { useStore } from "#lib/store";
import { useAction } from "#lib/react-utils";
import Modal from "#lib/Modal";
import {
  usePaneMotion,
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "../pages/page-state";
import "./AppShell.css";
import { captureLayoutMotion } from "#lib/layout-motion";
import { scrollEdges } from "#lib/scrollEdges";
import { sectionHref } from "#lib/navigation";
import CompactNav from "./CompactNav";
import type { Section } from "#lib/types";
import { usePage } from "#lib/router";
import { goto } from "#lib/router";
import { demo, ui, notify, resetDemo, saveDemo } from "#lib/demo";
import { palettes } from "#lib/palettes";
import { appearance, appearanceOptions, setAppearance } from "#lib/appearance";
import {
  demoSettings,
  populationOptions,
  setNearbyPeople,
  setProfileCards,
} from "#lib/demo-settings";
import BottomNav from "./BottomNav";
import Icon from "./Icon";
import ShareProfile from "./ShareProfile";
import ProfilePage from "#lib/pages/ProfilePage";
import EventsPage from "#lib/pages/EventsPage";
import SpacesPage from "#lib/pages/SpacesPage";
import ChatsPage from "#lib/pages/ChatsPage";
import PeoplePage from "#lib/pages/PeoplePage";
import { panels, openPanel, closePanel, panelFromUrl } from "#lib/panels";
type Props = {
  section: Section;
} & (
  | {
      preview: true;
      children?: never;
    }
  | {
      preview?: false;
      children: ReactNode;
    }
);

export default function AppShell({
  section,
  children,
  preview = false,
}: Props) {
  useStore();
  const page = usePage();
  const state = useMutableState(() => ({
    menuOpen: false,
    searchOpen: false,
    adding: false,
    newTitle: "",
    newDate: "2026-10-30",
    newTime: "18:00–21:00",
    newLocation: "xHain Hack & Makespace",
    desktop: true,
  }));
  const mainEdges = useAction(scrollEdges, { mode: "window" });
  const paneEdges = useAction(scrollEdges, { mode: "element", zIndex: 74 });
  const refs = useRef({
    previousSection: null as Section | null,
    paneNode: undefined as HTMLElement | undefined,
    previousPanel: "" as any,
    shellNode: undefined as HTMLElement | undefined,
    previousOpen: undefined as boolean | undefined,
  }).current;
  const paneMotion = usePaneMotion((node) => {
    refs.paneNode = node;
    paneEdges(node ?? null);
  });
  useLayoutEffect(() => {
    const next = section;
    let cancelled = false,
      frame = 0;
    if (refs.previousSection && refs.previousSection !== next) {
      demo.sectionScroll[refs.previousSection] = window.scrollY;
      untrack(saveDemo);
    }
    refs.previousSection = next;
    tick().then(() => {
      if (!cancelled)
        frame = requestAnimationFrame(() => {
          window.scrollTo({
            top: demo.sectionScroll[next] || 0,
            behavior: "instant",
          });
        });
    });
    return () => {
      cancelled = true;
      cancelAnimationFrame(frame);
    };
  }, [section]);

  useEffect(() => {
    void section;
    state.menuOpen = false;
    state.searchOpen = false;
  }, [section]);

  useEffect(() => {
    ui.search = demo.sectionQueries[section] || "";
  }, [section]);

  let panel = panels.selected;

  useEffect(() => {
    const key = panel
      ? panel.kind === "share"
        ? "share"
        : `${panel.kind}:${panel.id}`
      : "";
    if (key !== refs.previousPanel) {
      refs.previousPanel = key;
      if (key)
        tick().then(() =>
          refs.paneNode?.scrollTo({ top: 0, behavior: "instant" }),
        );
    }
  }, [panel?.kind, panel && "id" in panel ? panel.id : undefined]);


  useMount(() => {
    const media = window.matchMedia("(min-width:900px)");
    const update = () => (state.desktop = media.matches);
    update();
    media.addEventListener("change", update);
    return () => media.removeEventListener("change", update);
  });

  useEffect(() => {
    panels.selected = panelFromUrl(page.shallow?.url ?? page.url);
  }, [page.shallow?.url.href, page.url.href]);

  useMount(() => {
    const restore = () =>
      (panels.selected = panelFromUrl(new URL(location.href)));
    window.addEventListener("popstate", restore);
    return () => window.removeEventListener("popstate", restore);
  });

  useMount(() => {
    const escape = (event: KeyboardEvent) => {
      if (event.key === "Escape" && state.menuOpen) {
        state.menuOpen = false;
        return;
      }
      if (
        event.key === "Escape" &&
        panels.selected &&
        !document.querySelector("dialog[open]")
      )
        closePanel();
    };
    document.addEventListener("keydown", escape);
    return () => document.removeEventListener("keydown", escape);
  });

  function palette(value: string) {
    const url = new URL(window.location.href);
    url.searchParams.set("palette", value);
    goto(url.pathname + url.search + url.hash, { reset: false });
  }

  function add() {
    if (section === "people") goto(sectionHref("add_contact"));
    else if (section === "posts")
      goto(sectionHref("posts", { query: { compose: "1" } }));
    else state.adding = true;
  }

  function saveNew(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!state.newTitle.trim()) return;
    const id = crypto.randomUUID();
    if (section === "events") {
      demo.events.unshift({
        ...demo.events[0],
        id,
        title: state.newTitle.trim(),
        venue: state.newLocation,
        date: new Intl.DateTimeFormat("en", {
          weekday: "short",
          month: "short",
          day: "numeric",
        }).format(new Date(state.newDate + "T12:00:00")),
        time: state.newTime,
        attendees: [],
        going: true,
        description:
          "A new invitation to get together. Created in this browser demo.",
      });
    } else {
      demo.spaces.unshift({
        ...demo.spaces[0],
        id,
        title: state.newTitle.trim(),
        address: state.newLocation,
        visitors: [],
        description:
          "A new place for people to meet. Created in this browser demo.",
        saved: true,
      });
    }
    saveDemo();
    state.adding = false;
    state.newTitle = "";
    notify(
      section === "events"
        ? "Your event has been added to the demo."
        : "Your space has been added to the demo.",
    );
  }

  return (
    <LayoutMotion open={!!panel} root={()=>refs.shellNode}>
      <div
        inert={!!panel && !state.desktop}
        className={[
          "sc-appshell",
          "app-shell",
          !!panel ? "context-open" : "",
          section === "add_contact" ? "detail-open" : "",
          section === "events" || section === "spaces" ? "map-section" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        ref={(node) => {
          refs.shellNode = node ?? undefined;
        }}
      >
        <div
          className={["sc-appshell", "compact-header"]
            .filter(Boolean)
            .join(" ")}
        >
          <CompactNav
            active={section}
            palette={ui.palette}
            onMenu={() => (state.menuOpen = !state.menuOpen)}
            onShare={() => openPanel({ kind: "share" })}
          ></CompactNav>
        </div>
        <header
          className={["sc-appshell", "app-header"].filter(Boolean).join(" ")}
        >
          <div
            className={["sc-appshell", "header-left"].filter(Boolean).join(" ")}
          >
            <button
              aria-label={"Open menu"}
              aria-expanded={state.menuOpen}
              onClick={() => (state.menuOpen = !state.menuOpen)}
              className={["sc-appshell", "utility more-toggle"]
                .filter(Boolean)
                .join(" ")}
            >
              <Icon name={"more"}></Icon>
            </button>
            <div
              className={["sc-appshell", "desktop-utilities"]
                .filter(Boolean)
                .join(" ")}
            >
              <button
                aria-label={"Open settings"}
                aria-expanded={state.menuOpen}
                onClick={() => (state.menuOpen = !state.menuOpen)}
                className={["sc-appshell", "utility"].filter(Boolean).join(" ")}
              >
                <Icon name={"settings"}></Icon>
              </button>
              <button
                aria-label={"Search this section"}
                aria-expanded={state.searchOpen}
                onClick={() => {
                  state.searchOpen = !state.searchOpen;
                }}
                className={["sc-appshell", "utility"].filter(Boolean).join(" ")}
              >
                <Icon name={"search"}></Icon>
              </button>
            </div>
          </div>
          <div
            className={["sc-appshell", "header-right"]
              .filter(Boolean)
              .join(" ")}
          >
            <button
              aria-label={"Share your profile"}
              aria-expanded={panel?.kind === "share"}
              aria-controls={"context-pane"}
              onClick={() => openPanel({ kind: "share" })}
              className={["sc-appshell", "utility share"]
                .filter(Boolean)
                .join(" ")}
            >
              <Icon name={"share"}></Icon>
            </button>
            <button
              aria-label={"Your profile"}
              aria-expanded={panel?.kind === "profile" && panel.id === "me"}
              onClick={() => openPanel({ kind: "profile", id: "me" })}
              className={["sc-appshell", "my-profile"]
                .filter(Boolean)
                .join(" ")}
            >
              <img
                src={demo.me.avatar}
                alt={""}
                className={["sc-appshell"].filter(Boolean).join(" ")}
              />
            </button>
          </div>
        </header>
        {state.menuOpen ? (
          <>
            <div
              aria-label={"Demo menu"}
              className={["sc-appshell", "menu"].filter(Boolean).join(" ")}
            >
              <button
                aria-label={"Close settings"}
                onClick={() => (state.menuOpen = false)}
                className={["sc-appshell", "close"].filter(Boolean).join(" ")}
              >
                {"×"}
              </button>
              <h2 className={["sc-appshell"].filter(Boolean).join(" ")}>
                {"Make yourself at home."}
              </h2>
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {"Appearance"}
                <select
                  aria-label={"Appearance"}
                  value={appearance.preference}
                  onChange={(e) => setAppearance(e.currentTarget.value)}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                >
                  {appearanceOptions.map((option, __index) => (
                    <Fragment key={__index}>
                      <option
                        value={option.value}
                        className={["sc-appshell"].filter(Boolean).join(" ")}
                      >
                        {option.label}
                      </option>
                    </Fragment>
                  ))}
                </select>
              </label>
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {"Color palette"}
                <select
                  aria-label={"Color palette"}
                  value={ui.palette}
                  onChange={(e) => palette(e.currentTarget.value)}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                >
                  {palettes.map((p, __index) => (
                    <Fragment key={__index}>
                      <option
                        value={p.id}
                        className={["sc-appshell"].filter(Boolean).join(" ")}
                      >
                        {p.name}
                      </option>
                    </Fragment>
                  ))}
                </select>
              </label>
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {"Sample population"}
                <select
                  aria-label={"Sample population"}
                  value={demoSettings.nearbyPeople}
                  onChange={(e) => setNearbyPeople(e.currentTarget.value)}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                >
                  {populationOptions.map((count, __index) => (
                    <Fragment key={__index}>
                      <option
                        value={count}
                        className={["sc-appshell"].filter(Boolean).join(" ")}
                      >
                        {count}
                        {" people"}
                      </option>
                    </Fragment>
                  ))}
                </select>
              </label>
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {"People card style"}
                <select
                  aria-label={"People card style"}
                  value={demoSettings.profileCards}
                  onChange={(e) => setProfileCards(e.currentTarget.value)}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                >
                  <option
                    value={"background"}
                    className={["sc-appshell"].filter(Boolean).join(" ")}
                  >
                    {"Background with portrait"}
                  </option>
                  <option
                    value={"portrait"}
                    className={["sc-appshell"].filter(Boolean).join(" ")}
                  >
                    {"Full portrait · reveal background"}
                  </option>
                </select>
              </label>
              <div
                className={["sc-appshell", "swatches"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {palettes.map((p, __index) => (
                  <Fragment key={__index}>
                    <button
                      title={p.description}
                      aria-label={`Use ${p.name} palette`}
                      onClick={() => palette(p.id)}
                      style={{ background: p.swatch }}
                      className={[
                        "sc-appshell",
                        ui.palette === p.id ? "chosen" : "",
                      ]
                        .filter(Boolean)
                        .join(" ")}
                    ></button>
                  </Fragment>
                ))}
              </div>
              <button
                onClick={() => {
                  state.searchOpen = !state.searchOpen;
                  state.menuOpen = false;
                }}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Search this section "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"⌕"}
                </span>
              </button>
              <a
                href={sectionHref("add_contact", {
                  palette: ui.palette,
                  url: page.url,
                })}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Add a contact "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"+"}
                </span>
              </a>
              <a
                href={"/dev/artboards"}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Artboard explorer "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"↗"}
                </span>
              </a>
              <a
                href={`/dev/preview?palette=${ui.palette}`}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Component library "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"↗"}
                </span>
              </a>
              <a
                href={"/proof/index.html"}
                className={["sc-appshell", "menu-item"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Watch UI walkthroughs "}
                <span className={["sc-appshell"].filter(Boolean).join(" ")}>
                  {"↗"}
                </span>
              </a>
              <button
                onClick={() => {
                  resetDemo();
                  state.menuOpen = false;
                }}
                className={["sc-appshell", "menu-item reset"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {"Reset example data"}
              </button>
              <p className={["sc-appshell"].filter(Boolean).join(" ")}>
                {"Interactive examples saved only in this browser."}
              </p>
            </div>
          </>
        ) : null}
        {state.searchOpen ? (
          <>
            <div
              className={["sc-appshell", "global-search"]
                .filter(Boolean)
                .join(" ")}
            >
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                <span
                  className={["sc-appshell", "sr-only"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {"Search "}
                  {section.replace("_", " ")}
                </span>
                <input
                  placeholder={`Search ${section.replace("_", " ")}…`}
                  aria-label={`Search ${section.replace("_", " ")}`}
                  value={ui.search}
                  onChange={(event) => {
                    ui.search = event.currentTarget.value;
                    demo.sectionQueries[section] = event.currentTarget.value;
                    saveDemo();
                  }}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                />
              </label>
              <button
                aria-label={"Close search"}
                onClick={() => {
                  state.searchOpen = false;
                  ui.search = "";
                }}
                className={["sc-appshell"].filter(Boolean).join(" ")}
              >
                {"×"}
              </button>
            </div>
          </>
        ) : null}
        <main
          id={"main-content"}
          className={["sc-appshell", "shell-stage"].filter(Boolean).join(" ")}
          ref={mainEdges}
        >
          {preview ? (
            <>
              <PeoplePage inShell></PeoplePage>
            </>
          ) : (
            <>{children}</>
          )}
        </main>
        <div
          className={["sc-appshell", "nav-position"].filter(Boolean).join(" ")}
        >
          <BottomNav active={section} palette={ui.palette}></BottomNav>
        </div>
        {["people", "posts", "events", "spaces"].includes(section) ? (
          <>
            <button
              aria-label={
                section === "people"
                  ? "Add contact"
                  : section === "posts"
                    ? "Create post"
                    : section === "events"
                      ? "Add event"
                      : "Add space"
              }
              onClick={add}
              className={["sc-appshell", "add-fab"].filter(Boolean).join(" ")}
            >
              {"+"}
            </button>
          </>
        ) : null}
        {ui.toast ? (
          <>
            <div
              role={"status"}
              className={["sc-appshell", "toast"].filter(Boolean).join(" ")}
            >
              {ui.toast}
            </div>
          </>
        ) : null}
      </div>
      {panel ? (
        <>
          <aside
            id={"context-pane"}
            role={"region"}
            aria-label={
              panel.kind === "share"
                ? "Share your profile"
                : panel.kind === "profile"
                  ? "Profile details"
                  : panel.kind === "chat"
                    ? "Chat details"
                    : panel.kind === "event"
                      ? "Event details"
                      : "Space details"
            }
            className={[
              "sc-appshell",
              "context-pane",
              panel.kind === "profile" ? "profile-pane" : "",
              panel.kind === "share" ? "share-dialog" : "",
            ]
              .filter(Boolean)
              .join(" ")}
            ref={paneMotion}
          >
            {panel.kind === "share" ? (
              <>
                <ShareProfile onClose={closePanel}></ShareProfile>
              </>
            ) : (
              <>
                {panel.kind === "profile" ? (
                  <>
                    <Fragment key={panel.id}>
                      <ProfilePage
                        personId={panel.id}
                        backLabel={section[0].toUpperCase() + section.slice(1)}
                        panel
                        onBack={closePanel}
                      ></ProfilePage>
                    </Fragment>
                  </>
                ) : (
                  <>
                    {panel.kind === "event" ? (
                      <>
                        <EventsPage
                          initialSelectedId={panel.id}
                          panel
                          onClose={closePanel}
                        ></EventsPage>
                      </>
                    ) : (
                      <>
                        {panel.kind === "space" ? (
                          <>
                            <SpacesPage
                              initialSelectedId={panel.id}
                              panel
                              onClose={closePanel}
                            ></SpacesPage>
                          </>
                        ) : (
                          <>
                            <ChatsPage
                              initialSelectedId={panel.id}
                              panel
                              onClose={closePanel}
                            ></ChatsPage>
                          </>
                        )}
                      </>
                    )}
                  </>
                )}
              </>
            )}
          </aside>
        </>
      ) : null}
      {state.adding ? (
        <>
          <Modal
            aria-label={section === "events" ? "Add event" : "Add space"}
            onClose={() => (state.adding = false)}
            className={["sc-appshell", "modal"].filter(Boolean).join(" ")}
          >
            <button
              aria-label={"Close new item"}
              onClick={() => (state.adding = false)}
              className={["sc-appshell", "close"].filter(Boolean).join(" ")}
            >
              {"×"}
            </button>
            <h2 className={["sc-appshell"].filter(Boolean).join(" ")}>
              {section === "events"
                ? "Make a plan. Invite your people."
                : "A new place to connect."}
            </h2>
            <form
              onSubmit={saveNew}
              className={["sc-appshell", "form-grid"].filter(Boolean).join(" ")}
            >
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {section === "events" ? "Event name" : "Space name"}
                <input
                  required
                  maxLength={120}
                  value={state.newTitle}
                  onChange={(event) => {
                    state.newTitle = event.currentTarget.value;
                  }}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                />
              </label>
              <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                {"Location"}
                <input
                  required
                  maxLength={180}
                  value={state.newLocation}
                  onChange={(event) => {
                    state.newLocation = event.currentTarget.value;
                  }}
                  className={["sc-appshell"].filter(Boolean).join(" ")}
                />
              </label>
              {section === "events" ? (
                <>
                  <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                    {"Date"}
                    <input
                      type={"date"}
                      required
                      value={state.newDate}
                      onChange={(event) => {
                        state.newDate = event.currentTarget.value;
                      }}
                      className={["sc-appshell"].filter(Boolean).join(" ")}
                    />
                  </label>
                  <label className={["sc-appshell"].filter(Boolean).join(" ")}>
                    {"Time"}
                    <input
                      required
                      value={state.newTime}
                      onChange={(event) => {
                        state.newTime = event.currentTarget.value;
                      }}
                      className={["sc-appshell"].filter(Boolean).join(" ")}
                    />
                  </label>
                </>
              ) : null}
              <button
                className={["sc-appshell", "button primary"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {section === "events" ? "Add event" : "Add space"}
              </button>
              <small className={["sc-appshell"].filter(Boolean).join(" ")}>
                {"Added only to this browser demo."}
              </small>
            </form>
          </Modal>
        </>
      ) : null}
    </LayoutMotion>
  );
}
