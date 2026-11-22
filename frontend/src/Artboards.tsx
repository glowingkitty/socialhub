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
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "#lib/pages/page-state";
import "./Artboards.css";
import { fixtureModules } from "#lib/previews";

export default function Artboards() {
  useStore();

  const preview = (component: string, variant = "") =>
    `/dev/preview/${component}?chrome=0${variant ? "&variant=" + encodeURIComponent(variant) : ""}`;

  const boards: Board[] = [
    {
      id: "137:1294",
      name: "People",
      entries: [
        {
          id: "people-list",
          label: "People · list",
          path: "/#people",
          nodes: "116:548 · 15:1084 · 154:2012",
        },
        {
          id: "people-profile",
          label: "People · open profile",
          path: "/?person=amina&panel=profile%3Aamina#people",
          nodes: "144:1577 · 15:1199",
        },
        {
          id: "people-travel",
          label: "People · travel groups",
          path:
            preview("pages/PeoplePage") +
            "&props=" +
            encodeURIComponent(JSON.stringify({ view: "travel" })),
          nodes: "116:667",
        },
        {
          id: "people-groups",
          label: "People · grouped cards",
          path: preview("PeopleGroup"),
          nodes: "116:667",
        },
        {
          id: "people-card",
          label: "Public profile card",
          path: preview("ProfileCard", "public"),
          nodes: "3:334 · 139:1811",
        },
      ],
    },
    {
      id: "137:1295",
      name: "Posts",
      entries: [
        {
          id: "posts-list",
          label: "Posts · feed",
          path: "/#posts",
          nodes: "1:2 · 2:64 · 154:2151",
        },
        {
          id: "posts-horizontal",
          label: "Post · horizontal media",
          path: preview("PostCard"),
          nodes: "116:770 · 130:1945 · 155:2862",
        },
        {
          id: "posts-vertical",
          label: "Post · vertical media",
          path: preview("PostCard", "portrait"),
          nodes: "118:920 · 130:2063",
        },
        {
          id: "posts-text",
          label: "Post · text only",
          path: preview("PostCard", "textOnly"),
          nodes: "118:946",
        },
        {
          id: "posts-video",
          label: "Post · video",
          path: preview("PostCard", "video"),
          nodes: "118:920 · 130:2185",
        },
        {
          id: "posts-fullscreen",
          label: "Post · fullscreen video",
          path: preview("PostMediaViewer", "video"),
          nodes: "130:2094 · 130:2218",
        },
        {
          id: "posts-comments",
          label: "Post · comments",
          path: preview("PostComments"),
          nodes: "123:1005",
          note: "Interactive local comments; use the feed for persistence.",
        },
      ],
    },
    {
      id: "137:1309",
      name: "Events",
      entries: [
        {
          id: "events-list",
          label: "Events · map and list",
          path: preview("pages/EventsPage", "list"),
          nodes: "1:75 · 15:1384 · 155:3318",
        },
        {
          id: "events-detail",
          label: "Events · detail",
          path: preview("pages/EventsPage", "detail"),
          nodes: "150:2615 · 132:3119 · 155:3767",
        },
        {
          id: "events-card",
          label: "Event card",
          path: preview("GatheringCard"),
          nodes: "123:973 · 132:3076 · 155:3755",
        },
        {
          id: "events-live",
          label: "Events · live route",
          path: "/#events",
          nodes: "137:1309",
          note: "RSVP and selected event are saved in this browser.",
        },
      ],
    },
    {
      id: "225:4885",
      name: "Spaces",
      entries: [
        {
          id: "spaces-list",
          label: "Spaces · map and list",
          path: preview("pages/SpacesPage", "list"),
          nodes: "225:4886 · 225:4914 · 225:5038",
        },
        {
          id: "spaces-detail",
          label: "Spaces · detail",
          path: preview("pages/SpacesPage", "detail"),
          nodes: "225:5017 · 225:4985 · 225:5063",
        },
        {
          id: "spaces-card",
          label: "Space card",
          path: preview("GatheringCard", "space"),
          nodes: "225:5447 · 225:5448 · 225:5458",
        },
        {
          id: "spaces-live",
          label: "Spaces · live route",
          path: "/#spaces",
          nodes: "225:4885",
        },
      ],
    },
    {
      id: "137:1310",
      name: "Chats",
      entries: [
        {
          id: "chats-list",
          label: "Chats · recent conversations",
          path: preview("pages/ChatsPage", "list"),
          nodes: "1:163 · 156:4008 · 156:3893",
        },
        {
          id: "chats-detail",
          label: "Chats · conversation",
          path: preview("pages/ChatsPage", "detail"),
          nodes: "156:4250 · 15:1555 · 156:4266",
        },
        {
          id: "chats-item",
          label: "Conversation row",
          path: preview("ChatListItem"),
          nodes: "126:1821 · 156:3982",
        },
        {
          id: "chats-bubble",
          label: "Incoming message",
          path: preview("MessageBubble"),
          nodes: "168:4420 · 169:4543",
        },
        {
          id: "chats-composer",
          label: "Message composer",
          path: preview("MessageComposer"),
          nodes: "225:5774",
        },
        {
          id: "chats-live",
          label: "Chats · live route",
          path: "/#chats",
          nodes: "137:1310",
          note: "Send messages here to verify browser-local persistence.",
        },
      ],
    },
    {
      id: "177:2787",
      name: "Add contact",
      entries: [
        {
          id: "contact-scanner",
          label: "Contact · scanner",
          path: preview("pages/AddContactPage", "scanner"),
          nodes: "13:623 · 189:2787 · 189:2805",
        },
        {
          id: "contact-manual",
          label: "Contact · manual entry",
          path: preview("pages/AddContactPage", "manual"),
          nodes: "14:683 · 194:2866 · 194:2853",
        },
        {
          id: "contact-add-platform",
          label: "Contact · scan another platform",
          path: preview("pages/AddContactPage", "add-platform"),
          nodes: "13:623 · 189:2787",
        },
        {
          id: "contact-social",
          label: "Contact · saved contact",
          path: preview("SocialContactDetail"),
          nodes: "199:3158 · 195:3251 · 199:3196 · 198:3131",
        },
        {
          id: "contact-form",
          label: "Contact form · bare component",
          path: preview("ContactForm"),
          nodes: "14:683 · 194:2866 · 194:2853",
        },
        {
          id: "contact-live",
          label: "Contact · real local add flow",
          path: "/#add_contact",
          nodes: "177:2787",
          note: "Scan a QR code, search a SocialHub username or paste a link, or swipe up / click to enter a contact. Saved only in this browser.",
        },
      ],
    },
    {
      id: "137:1407",
      name: "Profile",
      entries: [
        {
          id: "profile-member",
          label: "Profile · member",
          path: preview("pages/ProfilePage", "connected"),
          nodes: "144:1577 · 15:1199",
        },
        {
          id: "profile-own",
          label: "Profile · own and edit",
          path: preview("pages/ProfilePage", "own"),
          nodes: "137:1407",
        },
        {
          id: "profile-public",
          label: "Profile · public visitor",
          path: preview("pages/ProfilePage", "public"),
          nodes: "26:487 · 144:1461",
        },
        {
          id: "profile-posts",
          label: "Profile · posts tab",
          path: preview("pages/ProfilePage", "connected"),
          nodes: "46:599",
        },
        {
          id: "profile-about",
          label: "Profile · about tab",
          path: preview("pages/ProfilePage", "about"),
          nodes: "61:475",
        },
        {
          id: "profile-mutual",
          label: "Profile · mutual people tab",
          path: preview("pages/ProfilePage", "mutual"),
          nodes: "61:517",
        },
        {
          id: "profile-events",
          label: "Profile · events tab",
          path: preview("pages/ProfilePage", "events"),
          nodes: "61:490",
        },
        {
          id: "profile-projects",
          label: "Profile · projects tab",
          path: preview("pages/ProfilePage", "projects"),
          nodes: "61:504",
        },
        {
          id: "profile-share",
          label: "Profile · share and preferences",
          path: preview("ShareProfile"),
          nodes: "3:513 · 150:1654 · 210:3714",
          note: "Select what to share opens channel presets. Scanned connections require acceptance.",
        },
        {
          id: "profile-header",
          label: "Profile · header actions",
          path: preview("ProfileHeader"),
          nodes: "144:1577 · 15:1199 · 209:3474",
        },
      ],
    },
  ];

  const sizes = [
    { width: 162, name: "Compact", height: 197 },
    { width: 390, name: "Phone", height: 812 },
    { width: 768, name: "Tablet", height: 1024 },
    { width: 1512, name: "Desktop", height: 982 },
  ];

  const state = useMutableState(() => ({
    components: [] as Entry[],
    catalogueError: "",
    selected: boards[0].entries[0] as Entry,
    width: 390,
    palette: "terracotta",
    tall: false,
    loading: true,
  }));
  const refs = useRef({}).current;
  interface Entry {
    id: string;
    label: string;
    path: string;
    nodes: string;
    note?: string;
  }

  interface Board {
    id: string;
    name: string;
    entries: Entry[];
  }

  let height = state.tall
    ? Math.max(1100, sizes.find((size) => size.width === state.width)!.height)
    : sizes.find((size) => size.width === state.width)!.height;

  let frameUrl = (() => {
    const url = new URL(state.selected.path, "https://local.invalid");
    url.searchParams.set("palette", state.palette);
    if (url.pathname.startsWith("/dev/preview/")) {
      url.searchParams.set("width", String(state.width));
      url.searchParams.set("embedded", "1");
    }
    return url.pathname + url.search + url.hash;
  })();

  function choose(entry: Entry) {
    state.selected = entry;
    state.loading = true;
  }

  useMount(() => {
    let alive = true;
    (async () => {
      const results = await Promise.allSettled(
        Object.entries(fixtureModules)
          .filter(([path]) => path.includes("/components/"))
          .map(async ([path, loader]) => {
            const fixture = await loader();
            if (fixture.hidden) return [];
            const name = path.split("/").at(-1)!.replace(".preview.ts", "");
            return [
              {
                id: `component-${name}`,
                label: name,
                path: preview(name),
                nodes: "Component preview",
              },
              ...Object.keys(fixture.variants ?? {}).map((variant) => ({
                id: `component-${name}-${variant}`,
                label: `${name} · ${variant}`,
                path: preview(name, variant),
                nodes: "Component variant",
              })),
            ];
          }),
      );
      if (!alive) return;
      state.components = results
        .flatMap((result) =>
          result.status === "fulfilled" ? result.value : [],
        )
        .sort((a, b) => a.label.localeCompare(b.label));
      if (results.some((result) => result.status === "rejected"))
        state.catalogueError = "Some component fixtures could not be loaded.";
    })();
    return () => {
      alive = false;
    };
  });

  return (
    <>
      <title className={["sc-artboards"].filter(Boolean).join(" ")}>
        {"SocialHub · Artboard coverage"}
      </title>
      <meta
        name={"robots"}
        content={"noindex,nofollow,noarchive"}
        className={["sc-artboards"].filter(Boolean).join(" ")}
      />
      <div className={["sc-artboards", "artboards"].filter(Boolean).join(" ")}>
        <header className={["sc-artboards"].filter(Boolean).join(" ")}>
          <a
            href={"/dev/preview"}
            className={["sc-artboards"].filter(Boolean).join(" ")}
          >
            {"← Component library"}
          </a>
          <h1 className={["sc-artboards"].filter(Boolean).join(" ")}>
            {"Artboard coverage"}
          </h1>
          <p className={["sc-artboards"].filter(Boolean).join(" ")}>
            {
              "Seven saved Figma boards, live local flows, and isolated component states."
            }
          </p>
          <p
            className={["sc-artboards", "reference-note"]
              .filter(Boolean)
              .join(" ")}
          >
            {
              "Fresh Figma visual references are blocked by the current tool quota. These links use saved screenshots and metadata; coverage does not claim fresh, exact visual fidelity."
            }
          </p>
        </header>
        <div
          className={["sc-artboards", "workspace"].filter(Boolean).join(" ")}
        >
          <nav
            aria-label={"Artboard screens"}
            className={["sc-artboards"].filter(Boolean).join(" ")}
          >
            {boards.map((board, __index) => (
              <Fragment key={__index}>
                <details
                  open={board.name === "People"}
                  className={["sc-artboards"].filter(Boolean).join(" ")}
                >
                  <summary
                    className={["sc-artboards"].filter(Boolean).join(" ")}
                  >
                    {board.name}
                    <small
                      className={["sc-artboards"].filter(Boolean).join(" ")}
                    >
                      {board.id}
                    </small>
                  </summary>
                  {board.entries.map((entry, __index) => (
                    <Fragment key={__index}>
                      <button
                        aria-current={
                          state.selected.id === entry.id ? "true" : undefined
                        }
                        onClick={() => choose(entry)}
                        className={[
                          "sc-artboards",
                          state.selected.id === entry.id ? "chosen" : "",
                        ]
                          .filter(Boolean)
                          .join(" ")}
                      >
                        {entry.label}
                      </button>
                    </Fragment>
                  ))}
                </details>
              </Fragment>
            ))}
            <details className={["sc-artboards"].filter(Boolean).join(" ")}>
              <summary className={["sc-artboards"].filter(Boolean).join(" ")}>
                {"Individual components"}
                <small className={["sc-artboards"].filter(Boolean).join(" ")}>
                  {"Defaults and all registered variants"}
                </small>
              </summary>
              {state.components.map((entry, __index) => (
                <Fragment key={__index}>
                  <button
                    onClick={() => choose(entry)}
                    className={[
                      "sc-artboards",
                      state.selected.id === entry.id ? "chosen" : "",
                    ]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    {entry.label}
                  </button>
                </Fragment>
              ))}
              {state.catalogueError ? (
                <>
                  <p
                    role={"alert"}
                    className={["sc-artboards"].filter(Boolean).join(" ")}
                  >
                    {state.catalogueError}
                  </p>
                </>
              ) : null}
            </details>
          </nav>
          <main className={["sc-artboards"].filter(Boolean).join(" ")}>
            <div
              className={["sc-artboards", "controls"].filter(Boolean).join(" ")}
            >
              <div
                className={["sc-artboards", "selection"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <h2 className={["sc-artboards"].filter(Boolean).join(" ")}>
                  {state.selected.label}
                </h2>
                <p className={["sc-artboards"].filter(Boolean).join(" ")}>
                  {"Reference: "}
                  {state.selected.nodes}
                </p>
                {state.selected.note ? (
                  <>
                    <p className={["sc-artboards"].filter(Boolean).join(" ")}>
                      {state.selected.note}
                    </p>
                  </>
                ) : null}
              </div>
              <fieldset className={["sc-artboards"].filter(Boolean).join(" ")}>
                <legend className={["sc-artboards"].filter(Boolean).join(" ")}>
                  {"Actual viewport"}
                </legend>
                {sizes.map((size, __index) => (
                  <Fragment key={__index}>
                    <button
                      aria-pressed={state.width === size.width}
                      onClick={() => {
                        state.width = size.width;
                        state.loading = true;
                      }}
                      className={[
                        "sc-artboards",
                        state.width === size.width ? "active" : "",
                      ]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {size.name}
                      <span
                        className={["sc-artboards"].filter(Boolean).join(" ")}
                      >
                        {size.width}
                        {"px"}
                      </span>
                    </button>
                  </Fragment>
                ))}
              </fieldset>
              <div
                className={["sc-artboards", "options"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <label className={["sc-artboards"].filter(Boolean).join(" ")}>
                  {"Color palette"}
                  <select
                    value={state.palette}
                    onChange={(event) => {
                      state.palette = event.currentTarget.value;
                    }}
                    className={["sc-artboards"].filter(Boolean).join(" ")}
                  >
                    <option
                      value={"terracotta"}
                      className={["sc-artboards"].filter(Boolean).join(" ")}
                    >
                      {"Terracotta"}
                    </option>
                    <option
                      value={"lagoon"}
                      className={["sc-artboards"].filter(Boolean).join(" ")}
                    >
                      {"Lagoon"}
                    </option>
                    <option
                      value={"orchid"}
                      className={["sc-artboards"].filter(Boolean).join(" ")}
                    >
                      {"Orchid"}
                    </option>
                  </select>
                </label>
                <label
                  className={["sc-artboards", "height-option"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <input
                    type={"checkbox"}
                    checked={state.tall}
                    onChange={(event) => {
                      state.tall = event.currentTarget.checked;
                    }}
                    className={["sc-artboards"].filter(Boolean).join(" ")}
                  />
                  {"Tall canvas"}
                </label>
                <a
                  href={frameUrl}
                  target={"_blank"}
                  rel={"noreferrer"}
                  className={["sc-artboards", "button open-link"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {"Open this state ↗"}
                </a>
              </div>
            </div>
            <div
              className={["sc-artboards", "viewport-scroll"]
                .filter(Boolean)
                .join(" ")}
            >
              <div
                className={["sc-artboards", "frame-heading"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <span className={["sc-artboards"].filter(Boolean).join(" ")}>
                  {state.width}
                  {" × "}
                  {height}
                  {" CSS pixels · real iframe"}
                </span>
                <span
                  role={"status"}
                  className={["sc-artboards"].filter(Boolean).join(" ")}
                >
                  {state.loading ? "Loading…" : "Interactive preview"}
                </span>
              </div>
              <Fragment key={`${frameUrl}:${state.width}:${height}`}>
                <iframe
                  title={`${state.selected.label} at ${state.width} pixels`}
                  src={frameUrl}
                  onLoad={() => (state.loading = false)}
                  style={{ width: `${state.width}px`, height: `${height}px` }}
                  className={["sc-artboards"].filter(Boolean).join(" ")}
                ></iframe>
              </Fragment>
            </div>
            <p
              className={["sc-artboards", "footnote"].filter(Boolean).join(" ")}
            >
              {
                "The iframe changes the browser viewport, including media queries and fixed elements. Narrow windows scroll horizontally for desktop views. Local sample changes can be shared between previews; bare fixture callbacks may emit events instead of persisting data."
              }
            </p>
          </main>
        </div>
      </div>
    </>
  );
}
