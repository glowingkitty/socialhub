/**
 * The signed-in account sheet (sync, passkey, authenticator, devices, sign out). It opens from
 * Settings (••• → Account and profile, or Privacy and security), not from a name on screen.
 * Kept apart from AccountGate so the shell can open it without loading the real backend.
 */
import { observable } from "../store";

export const accountSheet = observable({ open: false });
export const openAccountSheet = () => { accountSheet.open = true; };
