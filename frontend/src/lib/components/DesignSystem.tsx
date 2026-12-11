import { useState } from "react";
import Catalog from "../../design-system/Catalog";
import tokens from "#lib/design/generated/catalog.json";
import BottomNav from "./BottomNav";
import InterestChips from "./InterestChips";
import MessageBubble from "./MessageBubble";
import PostCard from "./PostCard";
import ProfileHeader from "./ProfileHeader";
import ReportSheet from "./ReportSheet";
import chips from "./InterestChips.preview";
import message, { variants as messageStates } from "./MessageBubble.preview";
import post, { variants as postStates } from "./PostCard.preview";
import profile, { variants as profileStates } from "./ProfileHeader.preview";
import report from "./ReportSheet.preview";
import type { Section } from "#lib/types";
import "./DesignSystem.css";

interface Props {
  initialTheme?: "light" | "dark";
}

function ReportSample() {
  const [sample, setSample] = useState<"report" | "error" | null>(null);
  return (
    <div className="design-sample-row">
      <button type="button" className="button primary" onClick={() => setSample("report")}>Open report sheet</button>
      <button type="button" className="button outline" onClick={() => setSample("error")}>Try report error</button>
      {sample && <ReportSheet {...report} noun="post" onClose={() => setSample(null)} report={async (category) => {
        await new Promise((resolve) => setTimeout(resolve, 750));
        if (sample === "error") throw new Error("Sample request failed");
        return { id: "design-sample", result: "allowed", category };
      }} />}
    </div>
  );
}

const typography = tokens.groups.find(({ name }) => name === "typography")!.tokens
  .filter(({ type }) => type === "fontSize" || type === "weight")
  .map(({ id, type, css }) => (
    <div key={id}>
      <span style={{ [type === "fontSize" ? "fontSize" : "fontWeight"]: `var(--${id})` }} className="design-type-sample">
        {id.startsWith("weight") ? "SocialHub typography" : "Make time for good company."}
      </span>
      <small><code>--{id}</code> · {css}</small>
    </div>
  ));

const rules = [
  { title: "Wide and narrow layouts", body: "From 900 px on web, keep the section list visible beside its detail pane. A detail covers the list on narrower screens. Preserve the selected detail on a wide-screen tab switch." },
  { title: "Sheets and dialogs", body: "Use a bottom sheet on narrow screens and a centred card on wide screens. Scroll the sheet as a single surface when its content exceeds the viewport. Close with the close control, Escape on web, or a supported downward swipe. Return focus to the opener." },
  { title: "Scroll ownership", body: "Give the list and the detail pane independent scroll positions. Keep the underlying position when opening a sheet, menu or detail. Keep scroll affordances near the surface they control." },
  { title: "Menus and navigation", body: "Anchor an action menu to its trigger, keep it in the viewport, and dismiss it when an action is chosen or focus returns to the trigger. Keep the active tab visible and label its selected state." },
  { title: "Control states", body: "Give every interactive control a visible keyboard focus state. Hover previews the action, press confirms contact, and disabled controls cannot activate. Show loading in place and explain errors next to the affected control." },
  { title: "Motion", body: "Use position and opacity for navigation transitions. With reduced motion, use brief opacity changes or immediate feedback without movement." },
];

export default function DesignSystem({ initialTheme }: Props) {
  const [active, setActive] = useState<Section>("people");
  const [chip, setChip] = useState(false);
  return <Catalog {...tokens} title="SocialHub" initialTheme={initialTheme} rules={rules} typography={typography} sections={[
    { title: "Atoms", specimens: [
      { title: "Buttons", states: "Default, hover, pressed, disabled, loading and error", children:
        <div className="design-sample-row">
          <button type="button" className="button primary">Primary</button>
          <button type="button" className="button outline" data-design-state="hover">Hover</button>
          <button type="button" className="button outline" data-design-state="pressed">Pressed</button>
          <button type="button" className="button" disabled>Disabled</button>
          <button type="button" className="button" disabled aria-busy="true">Saving…</button>
          <div className="design-example-error"><button type="button" className="button outline">Retry</button><small className="error">Couldn’t save changes.</small></div>
        </div> },
      { title: "Inputs", states: "Empty, filled, disabled and invalid. Tab to inspect focus.", children:
        <div className="design-inputs">
          <label>Name <input placeholder="Your name" /></label>
          <label>City <input defaultValue="Berlin" /></label>
          <label>Disabled <input disabled defaultValue="On hold" /></label>
          <label>Email <input type="email" aria-invalid="true" aria-describedby="sample-email-error" defaultValue="hello@" />
            <small className="error" id="sample-email-error">Enter a complete email address.</small>
          </label>
        </div> },
      { title: "Chips", states: "Informational, shared interests and selected filter", wide: true, children:
        <div className="design-sample-row">
          <InterestChips {...chips} />
          <button type="button" className="button outline design-chip" aria-pressed={chip} onClick={() => setChip(!chip)}>Nearby</button>
        </div> },
    ] },
    { title: "Molecules", specimens: [
      { title: "Card", states: "Surface, contextual text and action", children:
        <div className="panel stack"><h3>Sunday drawing circle</h3><p>Bring a sketchbook and meet at the open studio.</p><div><button type="button" className="button outline">View details</button></div></div> },
      { title: "Chat bubbles", states: "Incoming, outgoing and deleted", children:
        <div className="design-messages"><MessageBubble {...message} /><MessageBubble {...messageStates.outgoing} /><MessageBubble {...messageStates.deleted} /></div> },
    ] },
    { title: "Organisms", specimens: [
      { title: "Post cards", states: "Text post and photo post", wide: true, children:
        <div className="design-pair"><PostCard {...postStates.textOnly} sharedLink guestPublic /><PostCard {...post} sharedLink guestPublic /></div> },
      { title: "Profile headers", states: "Default and connection pending", wide: true, children:
        <div className="design-pair"><ProfileHeader {...profile} /><ProfileHeader {...profileStates.pending} /></div> },
      { title: "Sheet", states: "Open, checking, answer and error. Use Close or Escape to return.", children: <ReportSample /> },
      { title: "Navigation bar", states: "Default and active tab. Select any tab to preview it.", children:
        <BottomNav active={active} preview={{ href: "#design-section-3", select: setActive }} /> },
    ] },
  ]} />;
}
