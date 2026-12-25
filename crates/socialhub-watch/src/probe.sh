# Read-only probe, run on the production server over SSH. Prints key=value lines only: numbers,
# HTTP codes and unit states, never a secret, an address or message content.
set -u
one() { awk -v k="$1" 'index($0, k "=") == 1 { v = substr($0, length(k) + 2) } END { gsub(/^["\047]|["\047]$/, "", v); printf "%s", v }' /etc/socialhub/stack.env /etc/socialhub/local.env 2>/dev/null; }
now=$(date +%s)
brevo=$(one SOCIALHUB_BREVO_API_KEY)
# From inside this server on IPv4, like the app: a refused address or key shows up here.
answer=$(curl -4 -sS --max-time 15 -w '\n%{http_code}' -K <(printf 'header = "api-key: %s"\n' "$brevo") https://api.brevo.com/v3/account 2>/dev/null)
echo "mail_code=${answer##*$'\n'}"
echo "mail_credits=$(printf '%s' "${answer%$'\n'*}" | jq -r '[.plan[]? | select(.creditsType == "sendLimit") | .credits] | add // empty' 2>/dev/null)"
echo "mail_errors=$(socialhub-compose logs --no-log-prefix --since 10m server worker 2>/dev/null | grep -cE 'email_delivery_unavailable|email failed')"
echo "billing_on=$([[ $(one SOCIALHUB_STRIPE_LIVE_ENABLED) == true ]] && echo 1 || echo 0)"
stripe=$(one SOCIALHUB_STRIPE_SECRET_KEY)
if [[ -n $stripe ]]; then
  # Events Stripe could not deliver to the webhook: older than 10 minutes, from the last day.
  echo "webhook_undelivered=$(curl -4 -sS --max-time 15 -K <(printf 'user = "%s:"\n' "$stripe") -G https://api.stripe.com/v1/events -d delivery_success=false -d limit=100 -d "created[gte]=$((now - 86400))" -d "created[lte]=$((now - 600))" 2>/dev/null | jq -r 'if .data then (.data | length) else "error" end' 2>/dev/null)"
fi
last=$(journalctl -u socialhub-backup.service --since -4d --no-pager -o short-unix 2>/dev/null | grep 'backup: ok' | tail -1 | cut -d. -f1)
echo "backup_age_h=$([[ -n $last ]] && echo $(((now - last) / 3600)) || echo 999)"
for unit in socialhub-backup socialhub-restore-test; do echo "unit_$unit=$(systemctl show -p Result --value "$unit.service")"; done
echo "probe=done"
