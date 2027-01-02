import type { ComponentProps } from "react";
import type { Person } from "#lib/types";
import type KeepSafeHost from "./KeepSafeHost";

type Props = ComponentProps<typeof KeepSafeHost>;
const people = ["Lena Hoffmann", "Ravi", "Elif Kaya"].map((name, i) => ({ id: `keep-safe-${i}`, name, avatar: "", connected: true, connectedAt: `2026-12-0${3 - i}` }) as Person); // i18n-ignore: preview fixture
const props: Props = { people, onSignUp: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "signup" })) };
export default props;
export const variants: Record<string, Props> = { two: { ...props, people: people.slice(0, 2) } };
