import { createPortal } from "react-dom";
import BottomSheet from "./BottomSheet";
import "./MapClusterSheet.css";

interface Props {
  heading: string;
  rows: { id: string; title: string; detail?: string }[];
  onClose: () => void;
  onOpen: (id: string) => void;
}

export default function MapClusterSheet({ heading, rows, onClose, onOpen }: Props) {
  return createPortal(<BottomSheet heading={heading} onClose={onClose} dragToDismiss>
    <ul className="map-cluster-list">
      {rows.map(row => <li key={row.id}><button type="button" onClick={() => onOpen(row.id)}>
        <strong>{row.title}</strong>
        {row.detail && <small>{row.detail}</small>}
      </button></li>)}
    </ul>
  </BottomSheet>, document.body);
}
