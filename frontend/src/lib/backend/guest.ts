import { createContext, useContext } from "react";

export type GuestAccountTab = "signup" | "login" | "link";
export type OpenGuestAccount = (tab: GuestAccountTab, options?: { fromProfile?: boolean; reason?: string }) => void;
export const GuestAccount = createContext<OpenGuestAccount | null>(null);
export const useGuestAccount = () => useContext(GuestAccount);
