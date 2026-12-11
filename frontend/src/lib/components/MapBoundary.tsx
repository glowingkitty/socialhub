import { Component, type ReactNode } from "react";
import "./MapBoundary.css";
import { t } from "#lib/i18n";

interface Props {
  children: ReactNode;
  autoRetry?: boolean;
}

interface State {
  failed: boolean;
}

/**
 * A map error never breaks the page: the map area shows a short note and a retry instead.
 * (Prototype: nothing is logged, so no coordinates end up in logs.)
 */
export default class MapBoundary extends Component<Props, State> {
  state: State = { failed: false };
  static getDerivedStateFromError(): State {
    return { failed: true };
  }
  private didRetry = false;

  componentDidCatch() {
    if (!this.props.autoRetry || this.didRetry) return;
    this.didRetry = true;
    this.setState({ failed: false });
  }

  render() {
    if (!this.state.failed) return this.props.children;
    return (
      <div className="map-error" role="status" data-component="MapBoundary">
        <p>{t("places.mapFailed")}</p>
        <button type="button" className="button" onClick={() => this.setState({ failed: false })}>
          {t("common.retry")}
        </button>
      </div>
    );
  }
}
