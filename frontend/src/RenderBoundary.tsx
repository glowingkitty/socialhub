import { Component, type ReactNode } from "react";
import { REAL_BACKEND } from "#lib/backend/mode";
import ContactRecovery from "#lib/components/ContactRecovery";
import { recoverLocalContacts } from "#lib/demo";
import { t } from "#lib/i18n";

export default class RenderBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };
  static getDerivedStateFromError() {
    return { failed: true };
  }
  render() {
    if (!this.state.failed) return this.props.children;
    return (
      <div className="signal-import-shell">
        {REAL_BACKEND ? (
          <section className="signal-import">
            <h1>{t("shell.appCouldNotOpen")}</h1>
            <button type="button" onClick={() => location.reload()}>{t("shell.reload")}</button>
          </section>
        ) : (
          <ContactRecovery onRecover={(resetImported) => {
            recoverLocalContacts(resetImported);
            this.setState({ failed: false });
          }} />
        )}
      </div>
    );
  }
}
