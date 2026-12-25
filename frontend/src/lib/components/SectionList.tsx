import { Fragment, type ReactNode } from "react";
import { groupIcon, type ListGroup, type ListSection } from "#lib/list-groups";
import { REFINED } from "#lib/refined";
import SectionHeader from "./SectionHeader";
import "./SectionList.css";
import { t } from "#lib/i18n";

const flatListLabel = {
  people: "posts.a11yAllPeople",
  posts: "posts.a11yAllPosts",
  events: "posts.a11yAllEvents",
  spaces: "posts.a11yAllSpaces",
} as const;

interface Props<T> {
  section: ListSection;
  idPrefix?: string;
  groups: ListGroup<T>[];
  /** The group's own content (the section's existing grid or card list). */
  children: (group: ListGroup<T>, index: number) => ReactNode;
  /** Shown when there are no groups. */
  empty?: ReactNode;
}

/**
 * The list below the map in People, Posts, Events and Spaces: one section per group with
 * a two-line heading (small kicker above, large name below), or a flat list without
 * headings. Grouping itself comes from `list-groups.ts`.
 */
export default function SectionList<T>({ section, idPrefix = section, groups, children, empty }: Props<T>) {
  if (!groups.length) return <>{empty}</>;
  return (
    <div className="section-list" data-section={section} data-component="SectionList">
      {groups.map((group, index) => {
        const id = `${idPrefix}-group-${index}`;
        return (
          <section
            key={group.key}
            className="section-group"
            data-group={group.key}
            aria-labelledby={group.heading ? id : undefined}
            aria-label={group.heading ? undefined : t(flatListLabel[section])}
            data-component="SectionList"
          >
            {group.heading && REFINED ? (
              <header className={["group-heading", index > 0 ? "later" : ""].filter(Boolean).join(" ")} data-component="SectionList">
                <SectionHeader id={id} level={2} icon={groupIcon(group.key)} kicker={group.heading.kicker}>{group.heading.title}</SectionHeader>
              </header>
            ) : group.heading ? (
              <header className={["group-heading", index > 0 ? "later" : ""].filter(Boolean).join(" ")} data-component="SectionList">
                {group.heading.kicker ? (
                  <p className="group-kicker" data-component="SectionList">
                    {group.heading.kicker}
                  </p>
                ) : null}
                <h2 id={id} className="group-title" data-component="SectionList">
                  {group.heading.title}
                </h2>
              </header>
            ) : null}
            <Fragment>{children(group, index)}</Fragment>
          </section>
        );
      })}
    </div>
  );
}
