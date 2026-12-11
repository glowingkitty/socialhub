import { HANDSHAKE_ICON, HOUSE_ICON } from "./PeopleMap";
import type { MapLayers } from "#lib/people-map";
import { t } from "#lib/i18n";
import type { PlainKey } from "#lib/gatherings";

interface Props {
  /** The pin kinds that exist (before filtering): only those get a toggle. */
  kinds: MapLayers;
  layers: MapLayers;
  onChange: (layers: MapLayers) => void;
}

const LABELS: Record<keyof MapLayers, PlainKey> = { home: "places.legendHome", met: "places.legendMet" };

/**
 * The People map legend: what the two badges mean, and a toggle for each kind of pin
 * (docs/specs/people-map.md). Turning one off hides those pins; the choice stays on this device.
 */
export default function PeopleMapLegend({ kinds, layers, onChange }: Props) {
  const shown = (Object.keys(LABELS) as (keyof MapLayers)[]).filter((kind) => kinds[kind]);
  if (!shown.length) return null;
  return (
    <div className="people-map-legend" role="group" aria-label={t("places.mapPins")} data-component="PeopleMapLegend">
      {shown.map((kind) => (
        <button key={kind} type="button" aria-pressed={layers[kind]} onClick={() => onChange({ ...layers, [kind]: !layers[kind] })}>
          <span className={`people-map-legend-icon ${kind}`} aria-hidden="true" dangerouslySetInnerHTML={{ __html: kind === "home" ? HOUSE_ICON : HANDSHAKE_ICON }} />
          {t(LABELS[kind])}
        </button>
      ))}
    </div>
  );
}
