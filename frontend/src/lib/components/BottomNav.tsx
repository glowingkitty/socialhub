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
import "./BottomNav.css";
import { usePage } from "#lib/router";
import Icon from "./Icon";
import NavBadge from "./NavBadge";
import type { Section } from "#lib/types";
import { sectionHref } from "#lib/navigation";
interface Props {
  active: Section;
  palette?: string;
}
export default function BottomNav(props: Props) {
  useStore();
  const page = usePage();
  const { active, palette = "terracotta" } = props;
  const items = ["people", "posts", "events", "spaces", "chats"] as const;
  return (
    <>
      <nav
        aria-label={"Main navigation"}
        data-node-id={"2:35"}
        className={["bottom-nav"].filter(Boolean).join(" ")}
        data-component="BottomNav"
      >
        {items.map((item, index) => (
          <Fragment key={index}>
            <a
              href={sectionHref(item, { url: page.url.href, palette })}
              onClick={(e) => {
                e.currentTarget.href = sectionHref(item, { palette });
              }}
              aria-current={active === item ? "page" : undefined}
              data-component="BottomNav"
            >
              <Icon name={item} width={28} height={28}></Icon>
              <NavBadge section={item} />
              <span data-component="BottomNav">
                {item[0].toUpperCase() + item.slice(1)}
              </span>
            </a>
          </Fragment>
        ))}
      </nav>
    </>
  );
}
