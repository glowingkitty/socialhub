# Panic button: design proposal (LD-17, for discussion on 27 Dec)

Status: proposal only. Nothing is built until Marco decides.

## Goal

Someone under pressure (a border check, a raid, an abusive partner reaching for the phone) can
make SocialHub show nothing in a few seconds. It must not destroy data by accident.

## Proposal

Two levels, both reachable from Settings > Privacy > Lockdown mode and from a long press on the
app icon (Home Screen quick action) on iPhone:

1. **Lock now** (default, reversible): ends the session on this device at once. The app asks for
   its own code again, clears the app-switcher snapshot, notifications, Spotlight entries,
   widgets and Live Activities, and hides the last screen. Nothing is deleted. Normal unlock
   brings everything back.
2. **Wipe this device** (irreversible on this device only): deletes the local database, media,
   keys and the cached lockdown flag, and signs this device out. The account and the encrypted
   backup stay on the server, so the person gets everything back on a safe device with the
   normal account recovery (recovery key or passkey). Other devices aren't touched.

Triggers to discuss:

- A quick action ("Lock SocialHub") and an optional Shortcuts/Action-button action.
- A **duress code**: an alternative app code that opens an empty-looking app and quietly runs
  "Lock now" or "Wipe this device" (the person's choice).
- No shake gesture or volume-button pattern (too many accidents).

## Honest limits

- A wiped device can't hide that SocialHub was installed.
- A duress code doesn't help against forensic copies taken before it is used.
- Others still have what they saved.
- Restoring needs the recovery key or a passkey. Without either, a wipe on the only device loses
  local-only data (drafts, unsent messages).

## Questions for Marco

1. Both levels, or "Lock now" only at first?
2. A duress code: yes or no? If yes, should it open an empty app or a normal-looking decoy?
3. Should "Wipe this device" also delete the encrypted backup on the server (lost for good), or
   never?
