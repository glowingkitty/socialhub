import { t } from "#lib/i18n";
import { testFlightInvite } from "#lib/navigation";
import icon from "./landing/icon.webp";
import "./GetTheApp.css";

/** The row that leads to the app's beta. */
export default function GetTheApp() {
  return <div className="get-the-app" data-component="GetTheApp">
    <img src={icon} alt="" width={52} height={52} />
    <div><strong>{t("onboarding.landingApp")}</strong><span>{t("onboarding.landingAppDevices")}</span></div>
    <a href={testFlightInvite}>{t("onboarding.landingBeta")}</a>
  </div>;
}
