import type { ComponentProps } from "react";
import ActionIcon, { type ActionIconName } from "./ActionIcon";
import Icon from "./Icon";
import "./GatheringAction.css";

type Props = {
  icon: ActionIconName | "share";
  label: string;
} & ({ href: string } | Omit<ComponentProps<"button">, "children">);

export default function GatheringAction({ icon, label, ...props }: Props) {
  const content = <>
    <span className="gathering-action-icon">
      {icon === "share" ? <Icon name="share" width={22} height={22} /> : <ActionIcon name={icon} size={23} />}
    </span>
    <span>{label}</span>
  </>;
  if ("href" in props) return <a className="gathering-action" href={props.href}
    target="_blank" rel="noopener noreferrer">{content}</a>;
  return <button type="button" className="gathering-action" {...props}>{content}</button>;
}
