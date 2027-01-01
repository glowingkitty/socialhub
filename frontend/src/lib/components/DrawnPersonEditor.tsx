/**
 * "Change it": the drawn person's hair or head covering, hair colour, skin, extras and background
 * (docs/specs/drawn-pictures.md). Every tile shows the person with that one part changed.
 * Native: DrawnPersonEditor.swift.
 */
import { useEffect, useRef, useState, type CSSProperties, type KeyboardEvent, type ReactNode } from "react";
import { t, useLanguage } from "#lib/i18n";
import { DRAWINGS, backgroundName, drawnPictureSrc, extraName, hairName, styleName, type DrawnPerson } from "#lib/drawn-pictures/drawn-picture";
import DrawnPictureTop from "./DrawnPictureTop";
import Lucide from "./Lucide";
import "./DrawnPicturePicker.css";

interface Option { id: string; label: string; colour?: string; picture?: DrawnPerson }

/** One choice of several: arrow keys move, like any radio group. */
function Choices({ label, options, value, kind, onChoose }: { label: string; options: Option[]; value?: string; kind: "tiles" | "colours"; onChoose: (id: string) => void }) {
  const group = useRef<HTMLDivElement>(null);
  const at = options.findIndex((option) => option.id === value);
  const move = (event: KeyboardEvent) => {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key];
    if (!step) return;
    event.preventDefault();
    const next = (Math.max(at, 0) + step + options.length) % options.length;
    onChoose(options[next].id);
    group.current?.querySelectorAll<HTMLElement>("button")[next]?.focus();
  };
  return <Row label={label}><div ref={group} className={`drawn-${kind}`} role="radiogroup" aria-label={label} onKeyDown={move}>
    {options.map((option, index) => <button key={option.id} type="button" role="radio" aria-checked={option.id === value} aria-label={option.label} title={option.label}
      tabIndex={index === Math.max(at, 0) ? 0 : -1} style={option.colour ? { "--drawn-colour": option.colour } as CSSProperties : undefined} onClick={() => onChoose(option.id)}>
      {option.picture ? <img src={drawnPictureSrc({ person: option.picture })} alt="" /> : null}</button>)}
  </div></Row>;
}
function Row({ label, children }: { label: string; children: ReactNode }) {
  return <div className="drawn-row"><h3>{label}</h3>{children}</div>;
}

export default function DrawnPersonEditor({ person: start, onDone }: { person: DrawnPerson; onDone: (person: DrawnPerson) => void }) {
  useLanguage();
  const [person, setPerson] = useState(start);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => heading.current?.focus(), []);
  const { rows } = DRAWINGS.people;
  const { hair, skin, background } = DRAWINGS.colours;
  const set = (part: Partial<DrawnPerson>) => setPerson((now) => ({ ...now, ...part }));
  const toggled = (extra: string) => person.extras.includes(extra) ? person.extras.filter((one) => one !== extra) : [...person.extras, extra];
  return <section className="drawn-picker drawn-editor" data-component="DrawnPersonEditor">
    <DrawnPictureTop picture={{ person }} />
    <div className="drawn-words"><h2 ref={heading} tabIndex={-1}>{t("drawings.editTitle")}</h2></div>
    <div className="drawn-body">
      <Choices kind="tiles" label={t("drawings.rowStyle")} value={person.style} onChoose={(style) => set({ style })}
        options={rows.style.map((style) => ({ id: style, label: styleName(style), picture: { ...person, style } }))} />
      <Choices kind="colours" label={t("drawings.rowHair")} value={person.hair} onChoose={(id) => set({ hair: id })}
        options={rows.hair.map((id) => ({ id, label: hairName(id), colour: hair[id] }))} />
      <Choices kind="colours" label={t("drawings.rowSkin")} value={person.skin} onChoose={(id) => set({ skin: id })}
        options={rows.skin.map((id, index) => ({ id, label: t("drawings.skinTone", { n: index + 1, total: rows.skin.length }), colour: skin[id] }))} />
      <Row label={t("drawings.rowExtras")}><div className="drawn-tiles" role="group" aria-label={t("drawings.rowExtras")}>
        {rows.extras.map((extra) => <button key={extra} type="button" aria-pressed={person.extras.includes(extra)} aria-label={extraName(extra)} title={extraName(extra)} onClick={() => set({ extras: toggled(extra) })}>
          <img src={drawnPictureSrc({ person: { ...person, extras: [extra] } })} alt="" /></button>)}
      </div></Row>
      <Choices kind="colours" label={t("drawings.rowBackground")} value={person.background} onChoose={(id) => set({ background: id })}
        options={rows.background.map((id) => ({ id, label: backgroundName(id), colour: background[id].plain }))} />
    </div>
    <div className="drawn-foot"><button type="button" className="drawn-main" onClick={() => onDone(person)} data-testid="drawn-done"><Lucide name="check" size={21} />{t("common.done")}</button></div>
  </section>;
}
