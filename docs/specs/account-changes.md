# Changing the username and the email address

Code: `crates/socialhub-server/src/account_changes.rs`, core `account_security.rs`
(`change_username`, `email_change_code`, `change_email`), ops `username_change`,
`email_change_code`, `email_change`. Test: `tests/account_security.rs`. Screens:
[account-page.md](account-page.md).

An account is its random id and its keys. Nothing is encrypted for, signed over or addressed by
the username or the email, so contacts, groups, links, codes, passkeys and backups keep working.

## Username

`PUT /me/username {username}` → `{account, next_change_at}`.

- Once every 30 days (`429 username_changed_recently_retry_in_<s>s`).
- Nobody else can take the old name for 90 days (`username_holds`); the person can take it back.
  The sign-up check treats it as taken. Deleting the account removes the hold.
- Connections see the new name at their next sync. Names already written into messages and posts
  as text don't change, and a name stored with an old chat message on a device stays there.

Both limits were decided by the owner on 1 January 2027.

## Email address

1. A fresh login check (`/me/security/reauth`: passkey, authenticator app or a code to the
   current address; 10 minutes).
2. `POST /me/email/code {email}` → `{verification_id}`: a code to the new address. An address that
   has an account gets the "you already have an account" email and the answer is the same. At most
   3 a minute and 10 an hour per account.
3. `PUT /me/email {email, verification_id, code}` → `{email}`. Codes sent to the old address stop
   working. The old address always gets a note, without the new address in it, and the other
   devices a push.

Devices renew their daily sign-in with the address they know and the account's key. So that a
change doesn't sign them out, the server keeps a keyed hash of the former address
(`former_emails`) until 90 days after it was last used; it works only together with the account's
key. The renewal tells the device the current address.

A suspended account can change neither. Stripe keeps the address typed at its checkout; it is
changed in Stripe's own customer page.

## Lost the old address and no passkey or authenticator app

Not built; needs the owner's decision.
