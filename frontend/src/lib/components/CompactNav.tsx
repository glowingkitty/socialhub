import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./CompactNav.css";
import { usePage } from "#lib/router";
import type { Section } from "#lib/types";
import { sectionHref } from "#lib/navigation";
import { openPanel } from "#lib/panels";
import Icon from "./Icon";
import NavBadge from "./NavBadge";
import { t } from "#lib/i18n";
interface Props {
  active: Section;
  palette?: string;
  onMenu: () => void;
  onShare: () => void;
}
const SECTION_KEYS = { people: "common.people", posts: "common.posts", events: "common.events", spaces: "common.spaces", chats: "common.chats" } as const;
export default function CompactNav(props: Props) {
  useStore();
  const page = usePage();
  const { active, palette = "terracotta", onMenu, onShare } = props;
  let openRef = useLocalValue(false);
  const items = ["people", "posts", "events", "spaces", "chats"] as const;
  const time = new Intl.DateTimeFormat("en-GB", {
    hour: "numeric",
    minute: "2-digit",
    timeZone: "Europe/Berlin",
  }).format(new Date());
  return (
    <>
      <div
        className={["compact-nav"].filter(Boolean).join(" ")}
        data-component="CompactNav"
      >
        <button
          aria-label={t("a11y.switchSection")}
          aria-expanded={openRef.current}
          onClick={() => (openRef.current = !openRef.current)}
          className={["section-switch"].filter(Boolean).join(" ")}
          data-component="CompactNav"
        >
          <Icon
            name={
              active === "profile"
                ? "people"
                : active === "add_contact"
                  ? "people"
                  : active
            }
          ></Icon>
          <span aria-hidden={"true"} data-component="CompactNav">
            ⌄
          </span>
        </button>
        <time data-component="CompactNav">{time}</time>
      </div>
      {openRef.current ? (
        <>
          <nav
            aria-label={t("a11y.compactNavigation")}
            className={["switcher"].filter(Boolean).join(" ")}
            data-component="CompactNav"
          >
            {items.map((item, index) => (
              <Fragment key={index}>
                <a
                  onClick={(e) => {
                    e.currentTarget.href = sectionHref(item, { palette });
                    openRef.current = false;
                  }}
                  href={sectionHref(item, { url: page.url.href, palette })}
                  aria-current={active === item ? "page" : undefined}
                  data-component="CompactNav"
                >
                  <Icon name={item}></Icon>
                  <NavBadge section={item} />
                  <span data-component="CompactNav">
                    {t(SECTION_KEYS[item])}
                  </span>
                </a>
              </Fragment>
            ))}
            <a
              onClick={(e) => {
                e.currentTarget.href = sectionHref("add_contact", { palette });
                openRef.current = false;
              }}
              href={sectionHref("add_contact", { url: page.url.href, palette })}
              data-component="CompactNav"
            >
              <span
                aria-hidden={"true"}
                className={["plus"].filter(Boolean).join(" ")}
                data-component="CompactNav"
              >
                +
              </span>
              <span data-component="CompactNav">{t("shell.navContact")}</span>
            </a>
            <a
              onClick={(e) => {
                e.preventDefault();
                openRef.current = false;
                openPanel({ kind: "profile", id: "me" });
              }}
              href={sectionHref("profile", { url: page.url.href, palette })}
              data-component="CompactNav"
            >
              <Icon name={"people"}></Icon>
              <span data-component="CompactNav">{t("common.profile")}</span>
            </a>
            <button
              onClick={() => {
                openRef.current = false;
                onShare();
              }}
              data-component="CompactNav"
            >
              <Icon name={"share"}></Icon>
              <span data-component="CompactNav">{t("common.share")}</span>
            </button>
            <button
              onClick={() => {
                openRef.current = false;
                onMenu();
              }}
              data-component="CompactNav"
            >
              <Icon name={"more"}></Icon>
              <span data-component="CompactNav">{t("common.more")}</span>
            </button>
          </nav>
        </>
      ) : null}
    </>
  );
}
