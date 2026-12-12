import { useEffect, useRef, useState, type CSSProperties } from "react";
import { OSM_ATTRIBUTION, TILE_URL, tilePosition } from "#lib/places";
import "./MapPreview.css";
import { t } from "#lib/i18n";
import "#lib/map-pin.css";
import { watchMapTheme } from "#lib/map-theme";
import { PLACE_PIN_TIP, placePinSvg } from "#lib/map-pin-svg";

watchMapTheme();

interface Props {
  latitude?: number;
  longitude?: number;
  /** Place name shown on the map's label chip. */
  label?: string;
  zoom?: number;
  /** Compact height (home address). */
  small?: boolean;
  /** When embedded in another control, show plain attribution. */
  passive?: boolean;
  /** Tapping the map opens this link (e.g. the address in a maps app). */
  href?: string;
  linkLabel?: string;
  /** Accessible name when no place label is shown. */
  description?: string;
  /** Draw a shaded circle of this radius (m) around the point instead of the pin (people-location.md). */
  areaMetres?: number;
}

const TILE = 256;
const tileOffsets = (radius: number) => Array.from({ length: radius * 2 + 1 }, (_, index) => index - radius);

/**
 * Small map preview: real OSM tiles around a point with the shared teardrop place pin
 * and attribution. Never a drawn placeholder: without coordinates there is no map at
 * all, and while tiles load a neutral skeleton shows.
 */
export default function MapPreview({ latitude, longitude, label, zoom = 16, small = false, href, linkLabel, description, passive = false, areaMetres }: Props) {
  const [loaded, setLoaded] = useState(false);
  const node = useRef<HTMLDivElement>(null);
  const [radius, setRadius] = useState({ x: 0, y: 0 });
  useEffect(() => {
    const element = node.current;
    if (!element) return;
    const resize = new ResizeObserver(([entry]) => {
      const x = Math.ceil(entry.contentRect.width / (2 * TILE));
      const y = Math.ceil(entry.contentRect.height / (2 * TILE));
      setRadius((current) => current.x === x && current.y === y ? current : { x, y });
    });
    resize.observe(element);
    return () => resize.disconnect();
  }, [latitude !== undefined && longitude !== undefined]);
  if (typeof latitude !== "number" || typeof longitude !== "number") return null;
  const tile = tilePosition(latitude, longitude, zoom);
  const baseX = Math.floor(tile.x);
  const baseY = Math.floor(tile.y);
  const offsetX = (tile.x - baseX) * TILE;
  const offsetY = (tile.y - baseY) * TILE;
  const count = 2 ** zoom;
  return (
    <div
      ref={node}
      className={["map-preview", "located", small ? "small" : ""].filter(Boolean).join(" ")}
      data-loaded={loaded || undefined}
      role={href ? undefined : "img"}
      aria-label={href ? undefined : label ? t("places.mapOf", { label }) : (description ?? t("places.mapOfMeetingPlace"))}
    >
      <div className="map-tiles" style={{ transform: `translate(${-offsetX}px, ${-offsetY}px)` }}>
        {tileOffsets(radius.y).flatMap((row) =>
          tileOffsets(radius.x).map((column) => {
            const x = (((baseX + column) % count) + count) % count;
            const y = baseY + row;
            if (y < 0 || y >= count) return null;
            return (
              <img
                key={`${column}:${row}`}
                src={`${TILE_URL}/${zoom}/${x}/${y}.png`}
                alt=""
                width={TILE}
                height={TILE}
                loading="lazy"
                decoding="async"
                draggable={false}
                onLoad={() => setLoaded(true)}
                style={{ left: column * TILE, top: row * TILE }}
              />
            );
          }),
        )}
      </div>
      {areaMetres ? (
        <span
          className="map-area"
          data-testid="map-area"
          aria-hidden="true"
          style={{ "--area-px": `${Math.round(areaMetres / ((156543.03392 * Math.cos((latitude * Math.PI) / 180)) / 2 ** zoom))}px` } as CSSProperties}
        />
      ) : (
      /* The pin's tip marks the point (the map's centre). */
      <span
        className="place-pin map-pin"
        style={{ "--pin-tip-x": `${PLACE_PIN_TIP.x}px`, "--pin-tip-y": `${PLACE_PIN_TIP.y}px` } as CSSProperties}
        aria-hidden="true"
        dangerouslySetInnerHTML={{ __html: placePinSvg() }}
      />
      )}
      {label ? <span className="map-label">{label}</span> : null}
      {href ? <a className="map-open" href={href} target={href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer" aria-label={linkLabel ?? t("places.openInMaps")} /> : null}
      {passive ? <span className="map-attribution">{OSM_ATTRIBUTION}</span>
        : <a className="map-attribution" href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener noreferrer">{OSM_ATTRIBUTION}</a>}
    </div>
  );
}
