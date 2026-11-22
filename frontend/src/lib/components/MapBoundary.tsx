import { Component, type ReactNode } from "react";
import "./MapBoundary.css";

interface State {
  failed: boolean;
}

/**
 * A map error never breaks the page: the map area shows a short note and a retry instead.
 * (Prototype: nothing is logged, so no coordinates end up in logs.)
 */
export default class MapBoundary extends Component<{ children: ReactNode }, State> {
  state: State = { failed: false };
  static getDerivedStateFromError(): State {
    return { failed: true };
  }
  render() {
    if (!this.state.failed) return this.props.children;
    return (
      <div className="map-error" role="status" data-component="MapBoundary">
        <p>The map couldn’t be shown.</p>
        <button type="button" className="button" onClick={() => this.setState({ failed: false })}>
          Try again
        </button>
      </div>
    );
  }
}
