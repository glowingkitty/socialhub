import FocusMenu from "./FocusMenu";
import "./ChatActionsMenu.css";

export interface MenuAction {
  id: string;
  label: string;
  danger?: boolean;
  run: () => void;
}

interface Props {
  label: string;
  actions: MenuAction[];
  anchor: { x: number; y: number };
  /** Focus goes back here when the menu closes. */
  opener: HTMLElement | null;
  onClose: () => void;
}

/**
 * A small action menu (post, comment and profile options) on the shared FocusMenu layer: the page
 * behind blurs and dims, a tap outside or on the ••• button again closes it.
 */
export default function ActionsMenu({ label, actions, anchor, opener, onClose }: Props) {
  return <FocusMenu label={label} anchor={{ ...anchor, align: "end" }} opener={opener} onClose={onClose}>
    {(close) => <div role="menu" aria-label={label} className="focus-menu-list" data-component="ChatActionsMenu"
      onKeyDown={(event) => {
        if (event.key === "Tab") {
          event.preventDefault();
          close();
        }
      }}>
      {actions.map((action) => (
        <button key={action.id} type="button" role="menuitem" tabIndex={-1} data-menu-item data-component="ChatActionsMenu"
          className={`focus-menu-item chat-menu-item ${action.danger ? "delete" : "archive"}`} data-danger={action.danger || undefined}
          onClick={() => close(action.run)}>
          <span className="chat-menu-dot" aria-hidden="true" />
          {action.label}
        </button>
      ))}
    </div>}
  </FocusMenu>;
}
