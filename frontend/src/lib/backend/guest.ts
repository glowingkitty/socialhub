import { createContext, useContext } from "react";

export type GuestAccountTab = "signup" | "login" | "link";
export const GuestAccount = createContext<((tab: GuestAccountTab) => void) | null>(null);
export const useGuestAccount = () => useContext(GuestAccount);
