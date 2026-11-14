import { Component, type ReactNode } from "react";
import { captureLayoutMotion } from "./layout-motion";

interface Props {
  open: boolean;
  root: () => HTMLElement | undefined;
  children: ReactNode;
}
/** React's snapshot lifecycle measures the current scrolled layout before DOM
 * mutation, and only when the pane changes. No per-keystroke geometry scans.
 */
export default class LayoutMotion extends Component<
  Props,
  object,
  (() => void) | null
> {
  getSnapshotBeforeUpdate(previous: Props) {
    return previous.open !== this.props.open
      ? captureLayoutMotion(this.props.root())
      : null;
  }
  componentDidUpdate(
    _previous: Props,
    _state: object,
    animate: (() => void) | null,
  ) {
    animate?.();
  }
  render() {
    return this.props.children;
  }
}
