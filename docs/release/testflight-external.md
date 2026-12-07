# SocialHub external TestFlight beta

## Beta App Description

SocialHub is a private social app for staying in touch with people you have met in person. Connect by scanning a code when you meet, then use end-to-end encrypted chats and share private posts with the people you have met. You can also browse events and community spaces.

## What to Test

- Send and reply to a message in a one-to-one chat. Record a voice message, try the on-device transcription, and play back the voice message.
- Publish a text post and a post with a photo. Try the People You've Met audience.
- Open a group chat and send a message. Create a small group with people you've connected with.
- With another tester in person, scan their connection QR code and open their profile and posts.
- Use Share to copy a profile link or post link, then open it on another device.

## Beta App Review Notes

Open Log in and enter appreview@socialhub.glowingkitty.com. Enter the password and the six-digit Authenticator code separately, then tap Log in with password. The code is in the field below. No email or authenticator app is needed for this demo account.

SocialHub is intended for people who have met in person. People can be empty in guest mode or on a fresh account until you connect with someone. In-person QR connecting cannot be tested remotely, so the demo account is already connected to Jamie Demo as someone you have met.

Open Jamie Demo from People or Chats to see the profile and sample posts. In Chats, open the direct conversation or the Sunday Walk group and send a message. In Posts, publish a text post and a photo post using the People You've Met audience. Open Events and Spaces to browse the public listings. If chat setup is still adding your device, leave the app open briefly and try again.

Guest mode is also available without email. Return to the signed-out screen and choose the guest option to try it.

Authenticator code: [paste the six digits from Vault]

## Feedback Email

contact@openmates.org

## Privacy Policy URL

https://socialhub.glowingkitty.com/legal/privacy

## Export compliance

SocialHub uses standard encryption for end-to-end protection and TLS. Use the standard-algorithms answer, including standard algorithms implemented outside Apple's operating system. The intended U.S. classification is mass-market software under Category 5, Part 2, ECCN 5D992.c once that classification is confirmed. Apple lists no U.S. documentation upload for standard algorithms. Applicable U.S. classification and reporting obligations still need to be satisfied. [BIS mass-market encryption guidance](https://www.bis.gov/learn-support/encryption-controls/mass-market) · [Apple encryption documentation table](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/)

France is separate. If distributing on the App Store in France, upload the French ANSSI encryption declaration when Apple requests it. Marco's reminder is 15 December. [Apple encryption documentation table](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/)

## App Store Connect checklist

1. Open Apps → SocialHub → TestFlight → External Testing → +. Name the group Friends and click Create.
2. Open TestFlight → Additional → Test Information. Choose English. Enter Beta App Description and Feedback Email. Complete Beta App Review Contact Information. Under Sign-In Information, select Sign-in Required and enter appreview@socialhub.glowingkitty.com. Enter the review password in Password. Paste Beta App Review Notes, replace its Authenticator code placeholder with the six digits from Vault, and save. [Apple review authentication guidance](https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review/)
3. For the Privacy Policy URL, open Distribution → App Privacy → Privacy Policy → Edit. Enter the URL and save. Use the approved policy before inviting testers. The canonical repository copy is marked draft and contains fields for Marco to confirm. [Apple App Privacy instructions](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)
4. If the build shows Missing Compliance, click Manage and complete the encryption questions using the section above.
5. Under External Testing → Friends → Add Builds, pick the processed platform, version and build, click Add, paste What to Test, then choose Submit Review or Start Testing as shown. Select Automatically notify testers if you want eligible testers notified when review clears.
6. Once the group has a build available, open Friends → Testers → Create Public Link → Open to Anyone → Tester Limit → Set Limit. Enter the number of friends invited and click Confirm. Share the link privately after approval.

[Apple test information](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-test-information/) · [Apple external testing instructions](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)

## Staging operator notes

The TestFlight build uses https://socialhub-api.glowingkitty.com/api. Vault location is **KV → socialhub/staging** (API path `kv/data/socialhub/staging`). The reviewer sign-in uses `app_review_password` and `app_review_code`. The demo contact uses `app_review_contact_password` for fixture setup only. The staging runtime token has read access. A Vault administrator can supply a token file scoped to patching this KV item as `SOCIALHUB_VAULT_WRITE_TOKEN_FILE` and run `scripts/staging-review-fixture.sh vault-provision`. It generates separate random passwords and a six-digit code, preserves existing fields and refuses to replace existing review credentials. Paste the reviewer credentials only into Apple's private Beta App Review fields.

Deploy the server and run `scripts/staging-review-fixture.sh seed` with the staging flag off. The task creates two regular email accounts with paid plans and validated profiles, marks them as permanent synthetic fixtures, closes their discovery and message requests, and starts an enrolled review device that adds new reviewer devices to the existing encrypted chats. Then set `SOCIALHUB_APP_REVIEW_LOGIN=true` in the host's staging configuration and recreate the server using `scripts/staging.sh "$HOME/.config/socialhub-staging/staging.env" deploy server`. Check a fresh reviewer sign-in and verify both chats can send messages before submitting the build.

`scripts/staging-review-fixture.sh reset` erases and recreates both fixture accounts and their contents. It invalidates any reviewer sessions and keeps the Vault credentials. Run it between review sessions. Keep the review device running while Apple may review the build. After review, turn the flag off, recreate the server, and stop the review device with the `review-stop` action in `scripts/staging.sh`.
