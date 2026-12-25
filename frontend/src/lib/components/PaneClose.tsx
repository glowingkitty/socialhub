import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";

/** Inside a back button: the × it shows when the item is open beside the list (refined.css). */
export default function PaneClose() {
  return REFINED ? <Lucide name="x" size={22} className="pane-close" /> : null;
}
