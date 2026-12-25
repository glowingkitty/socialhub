# Way back after a server release

`promote-server.mjs --release` and `production-deploy.sh` do not go back by themselves: if the check
after the release fails, the new version keeps running.

1. **Before the release:** `scripts/production-return.sh check OLD_SHA`. It fails when the old image is
   no longer on the server; then there is no quick way back, and the release waits.
2. **To go back:** `scripts/production-return.sh run OLD_SHA FAILED_SHA`. It sets the old tag in
   `/etc/socialhub/image.env`, restarts only server and worker, checks both images and the health,
   and moves `.local/production-deploy/FAILED_SHA.verified` to `.returned`, so the web release does
   not test against the wrong server.
   `.returned` alone doesn't mean the return worked: the record moves first, also when the return
   then fails. "NOT RETURNED" means the failed version still runs; "RETURN NOT CONFIRMED" means look
   at the server.
3. Request a sign-in code to see that emails go out. Tell whoever runs the web releases.

The database stays as it is. The old server and worker run on a database with a newer migration, but
the old `migrate` refuses it ("previously applied but is missing"). **So after a return, until a
version with that migration runs again: no `app-secret`, no switching payments and no plain
`socialhub-compose up -d`.** All of them start `migrate` first and stop there; the running version
keeps running, but the change you wanted doesn't take effect. `run` again repairs a stopped server.
A newer migration must only add things (columns with defaults, tables, indexes); check that first.

Test in E2B, with both real versions and the real compose.yaml (sign-in emails aren't covered there):
`git archive OLD_SHA | gzip -1 > old-source.tar.gz && e2b-run -- bash infra/hetzner/tests/return.sh old-source.tar.gz OLD_SHA`
