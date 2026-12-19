import { useState } from "react";
import { createPortal } from "react-dom";
import { backend } from "#lib/backend";
import { demo } from "#lib/demo";
import { spaceChoices } from "#lib/event-space";
import { t } from "#lib/i18n";
import { circleContext } from "#lib/circles";
import { useStore } from "#lib/store";
import type { SpaceItem } from "#lib/types";
import ActionIcon from "./ActionIcon";
import SpaceComposer from "./SpaceComposer";
import "./EventSpacePicker.css";

/** The space an in-person event happens at: search or nearby, or a new space with a real address. */
export default function EventSpacePicker({ value, onChange }: { value: SpaceItem | null; onChange: (space: SpaceItem | null) => void }) {
  useStore();
  const [query, setQuery] = useState("");
  const [adding, setAdding] = useState(false);
  const choices = spaceChoices(demo.spaces, query, circleContext(demo.me).city);
  const create = backend().spaces?.create;
  return (
    <div className="event-space-picker" data-testid="event-space-picker">
      {value ? (
        <div className="event-space-chosen" role="group" aria-label={t("events.spaceChosen")}>
          <ActionIcon name="pin" size={20} />
          <span><strong>{value.title}</strong><small>{value.address}</small></span>
          <button type="button" className="button outline" onClick={() => onChange(null)}>{t("events.spaceChange")}</button>
        </div>
      ) : (
        <>
          <label>{t("events.space")}
            <input type="search" maxLength={120} value={query} autoComplete="off" placeholder={t("events.spaceSearch")}
              onChange={(e) => setQuery(e.currentTarget.value)} />
          </label>
          <small className="item-hint">{query.trim() ? t("events.spacesFound") : t("events.spacesNearby")}</small>
          {choices.length ? (
            <ul className="item-found" aria-label={t("events.spacesNearby")}>
              {choices.map((space) => (
                <li key={space.id}>
                  <button type="button" onClick={() => onChange(space)}>
                    <strong>{space.title}</strong><small>{[space.address, space.city].filter(Boolean).join(", ")}</small>
                  </button>
                </li>
              ))}
            </ul>
          ) : <p className="item-hint">{t("events.nothingFound")}</p>}
          <button type="button" className="button outline" disabled={!create} onClick={() => setAdding(true)}>{t("events.spaceAdd")}</button>
          <small className="item-hint">{t("events.spaceRequiredHint")}</small>
        </>
      )}
      {/* Outside the event form: a form inside a form would submit the event too. */}
      {adding && create ? createPortal(
        <SpaceComposer requirePoint onClose={() => setAdding(false)}
          onSave={async (draft) => { onChange(await create(draft)); }} />, document.body) : null}
    </div>
  );
}
