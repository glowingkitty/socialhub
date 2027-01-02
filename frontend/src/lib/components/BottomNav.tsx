import { Fragment } from "react";
import { useStore } from "#lib/store";
import "./BottomNav.css";
import { usePage } from "#lib/router";
import Icon from "./Icon";
import NavBadge from "./NavBadge";
import type { Section } from "#lib/types";
import { sectionHref } from "#lib/navigation";
import { HOME, TABS } from "#lib/home/switch";
import { switchTab } from "#lib/panels";
import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
interface Props {
  active: Section | null;
  palette?: string;
}

type NavigationProps = Props & (
  | { preview: { href: string; select: (section: Section) => void }; scrollRootToTop?: never }
  | { preview?: never; scrollRootToTop: () => void }
);
const SECTION_KEYS = { home: "common.home", people: "common.people", posts: "common.posts", events: "common.events", spaces: "common.spaces", chats: "common.chats" } as const;
export default function BottomNav(props: NavigationProps) {
  useStore();
  const page = usePage();
  const { active, palette = "terracotta" } = props;
  const items = TABS;
  return (
    <>
      <nav
        aria-label={t("a11y.mainNavigation")}
        data-node-id={"2:35"}
        className={["bottom-nav"].filter(Boolean).join(" ")}
        data-component="BottomNav"
      >
        {items.map((item, index) => (
          <Fragment key={index}>
            <a
              href={props.preview?.href ?? sectionHref(item, { url: page.url.href, palette, preservePanel: false })}
              onClick={(e) => {
                if (props.preview) {
                  e.preventDefault();
                  props.preview.select(item);
                  return;
                }
                if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
                e.preventDefault();
                switchTab(item, palette, window.matchMedia("(min-width: 900px)").matches, props.scrollRootToTop);
              }}
              data-section={item}
              aria-current={(HOME && active === "posts" ? "home" : active) === item ? "page" : undefined}
              data-component="BottomNav"
            >
              <Icon name={item} width={REFINED ? 22 : 28} height={REFINED ? 22 : 28}></Icon>
              <NavBadge section={item} />
              <span data-component="BottomNav">
                {t(SECTION_KEYS[item])}
              </span>
            </a>
          </Fragment>
        ))}
      </nav>
    </>
  );
}
