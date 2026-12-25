import type { AudienceKind } from "./AudienceIcon";
import Icon from "./Icon";
import Lucide from "./Lucide";

/** Who can see it in the refined design (docs/ui/refined, `aud`): filled heart, the bottom bar's filled people, globe. */
export default function ReachIcon({ value, size }: { value: AudienceKind; size: number }) {
  if (value === "met") return <Icon name="people" width={size} height={size} />;
  return <Lucide name={value === "close" ? "heart" : "globe"} size={size} filled={value === "close"} />;
}
