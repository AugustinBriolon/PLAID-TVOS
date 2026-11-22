#!/bin/zsh
# Opens web subscriptions in Stripe live mode (ADR 0030), the way the sandbox is set up: products, the five prices with
# their lookup keys, the customer portal and the webhook. Then it stores the webhook secret and the Worker's restricted
# key with wrangler. Keys are read hidden and never printed. Safe to run again: what exists is kept.
# Before running: activate the account, and create two keys in the Dashboard (Developers → API keys):
#   - a temporary secret key, used only by this script (roll it afterwards);
#   - the Worker's restricted key: Customers, Checkout Sessions, Subscriptions, Customer portal write; Prices read.
#     Accounts that cannot create restricted keys give the Worker a second, dedicated secret key instead.
set -eu
cd "$(dirname "$0")/../backend"

API="${STRIPE_API_BASE:-https://api.stripe.com/v1}"
WRANGLER="${WRANGLER:-npx wrangler}"
VERSION="2026-08-26.dahlia"
WEBHOOK_URL="https://plaid-tv.pages.dev/api/billing/stripe/webhook"
EVENTS=(checkout.session.completed checkout.session.async_payment_succeeded checkout.session.async_payment_failed
  customer.subscription.created customer.subscription.updated customer.subscription.deleted
  invoice.paid invoice.payment_failed charge.refunded charge.dispute.created)

read -s "SETUP_KEY?Clé secrète temporaire (sk_live_…) : "; echo
[[ "$SETUP_KEY" == sk_live_* ]] || { echo "Il faut une clé secrète du mode réel (sk_live_…)." >&2; exit 1; }

# stripe <method> <route> [curl --data-urlencode args…]: prints the JSON body, fails on a Stripe error.
stripe() {
  local method=$1 route=$2; shift 2
  local body
  body=$(curl -sS --max-time 30 -X "$method" -u "$SETUP_KEY:" -H "Stripe-Version: $VERSION" "$@" "$API$route")
  if [[ "$body" == *'"error"'* ]]; then
    echo "Stripe a refusé $method $route : $(printf '%s' "$body" | grep -o '"message": *"[^"]*"' | head -1)" >&2
    exit 1
  fi
  printf '%s' "$body"
}
first_id() { grep -o '"id": *"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/'; }

# field <name>: the first value of a JSON field in the response, so the first price of a list.
field() { grep -o "\"$1\": *\"*[^\",]*" | head -1 | sed 's/.*: *"*//'; }

ensure_product() { # id, name
  if curl -sS --max-time 30 -u "$SETUP_KEY:" -H "Stripe-Version: $VERSION" "$API/products/$1" | grep -q '"id": *"'"$1"'"'; then
    return
  fi
  stripe POST /products --data-urlencode "id=$1" --data-urlencode "name=$2" >/dev/null
  echo "Produit $2 : créé"
}

# A price that already carries the lookup key is kept as it is, on whatever product it belongs to: its amount is shown
# so it can be checked against the web portal's prices.
ensure_price() { # lookup key, product id, product name, amount in cents, interval or "once"
  local found
  found=$(stripe GET /prices -G --data-urlencode "lookup_keys[]=$1" --data-urlencode "active=true")
  if [ -n "$(printf '%s' "$found" | first_id)" ]; then
    local cents interval
    cents=$(printf '%s' "$found" | field unit_amount)
    interval=$(printf '%s' "$found" | field interval)
    echo "Prix $1 : déjà là, $((cents / 100)),$(printf '%02d' $((cents % 100))) € ${interval:-une fois} (attendu $(($4 / 100)),$(printf '%02d' $(($4 % 100))) €)"
    return
  fi
  ensure_product "$2" "$3"
  local args=(--data-urlencode "product=$2" --data-urlencode "currency=eur" --data-urlencode "unit_amount=$4"
    --data-urlencode "lookup_key=$1")
  [ "$5" = once ] || args+=(--data-urlencode "recurring[interval]=$5")
  stripe POST /prices "${args[@]}" >/dev/null
  echo "Prix $1 : créé"
}

ensure_price plaid.pro.monthly plaid_pro "Plaid Pro" 399 month
ensure_price plaid.pro.yearly plaid_pro "Plaid Pro" 3000 year
ensure_price plaid.ultra.monthly plaid_ultra "Plaid Ultra" 799 month
ensure_price plaid.ultra.yearly plaid_ultra "Plaid Ultra" 6000 year
ensure_price plaid.ultra.lifetime plaid_ultra "Plaid Ultra" 9900 once

# The portal lets a subscriber switch between the four subscription prices, cancel at period end and update payment.
# Stripe wants each price listed under the product it belongs to, so prices are grouped by their real product.
typeset -A BY_PRODUCT
for key in plaid.pro.monthly plaid.pro.yearly plaid.ultra.monthly plaid.ultra.yearly; do
  found=$(stripe GET /prices -G --data-urlencode "lookup_keys[]=$key" --data-urlencode "active=true")
  BY_PRODUCT[$(printf '%s' "$found" | field product)]+=" $(printf '%s' "$found" | first_id)"
done
PORTAL=(--data-urlencode "features[invoice_history][enabled]=true"
  --data-urlencode "features[payment_method_update][enabled]=true"
  --data-urlencode "features[customer_update][enabled]=true"
  --data-urlencode "features[customer_update][allowed_updates][]=email"
  --data-urlencode "features[subscription_cancel][enabled]=true"
  --data-urlencode "features[subscription_cancel][mode]=at_period_end"
  --data-urlencode "features[subscription_update][enabled]=true"
  --data-urlencode "features[subscription_update][default_allowed_updates][]=price"
  --data-urlencode "features[subscription_update][proration_behavior]=create_prorations")
index=0
for product in ${(k)BY_PRODUCT}; do
  PORTAL+=(--data-urlencode "features[subscription_update][products][$index][product]=$product")
  for price in ${=BY_PRODUCT[$product]}; do
    PORTAL+=(--data-urlencode "features[subscription_update][products][$index][prices][]=$price")
  done
  index=$((index + 1))
done
PORTAL+=(--data-urlencode "business_profile[privacy_policy_url]=https://plaid-tv.pages.dev/privacy/"
  --data-urlencode "default_return_url=https://plaid-tv.pages.dev/#compte")
DEFAULT_PORTAL=$(stripe GET /billing_portal/configurations -G --data-urlencode "is_default=true" | first_id || true)
if [ -n "$DEFAULT_PORTAL" ]; then
  stripe POST "/billing_portal/configurations/$DEFAULT_PORTAL" "${PORTAL[@]}" >/dev/null
  echo "Portail client : mis à jour"
else
  stripe POST /billing_portal/configurations "${PORTAL[@]}" >/dev/null
  echo "Portail client : créé. S'il n'est pas marqué par défaut, ouvrez Paramètres → Portail client et enregistrez."
fi

# A webhook's signing secret is only returned when the endpoint is created.
if stripe GET /webhook_endpoints -G --data-urlencode "limit=100" | grep -q "\"url\": *\"$WEBHOOK_URL\""; then
  echo "Webhook : déjà là, secret inchangé (pour le renouveler : Dashboard → Webhooks → Révéler / Faire tourner le secret)."
else
  args=(--data-urlencode "url=$WEBHOOK_URL" --data-urlencode "api_version=$VERSION")
  for event in $EVENTS; do args+=(--data-urlencode "enabled_events[]=$event"); done
  SECRET=$(stripe POST /webhook_endpoints "${args[@]}" | grep -o '"secret": *"whsec_[^"]*"' | sed 's/.*"\(whsec_[^"]*\)"$/\1/')
  [ -n "$SECRET" ] || { echo "Webhook créé, mais Stripe n'a pas renvoyé de secret." >&2; exit 1; }
  printf '%s' "$SECRET" | eval "$WRANGLER secret put STRIPE_WEBHOOK_SECRET"
  echo "Webhook : créé, secret enregistré dans le Worker"
fi

read -s "WORKER_KEY?Clé du Worker (rk_live_…, ou une clé secrète sk_live_… dédiée) : "; echo
case "$WORKER_KEY" in
  rk_live_*) ;;
  sk_live_*)
    # The temporary key is rolled right after this script: stored in the Worker, it would stop working.
    [ "$WORKER_KEY" != "$SETUP_KEY" ] || { echo "Créez une deuxième clé secrète pour le Worker : la clé temporaire va être révoquée." >&2; exit 1; }
    echo "Attention : une clé secrète donne tous les droits sur le compte. Gardez-la uniquement dans le Worker." ;;
  *) echo "Il faut une clé du mode réel (rk_live_… ou sk_live_…). Rien d'autre n'a été changé." >&2; exit 1 ;;
esac
printf '%s' "$WORKER_KEY" | eval "$WRANGLER secret put STRIPE_SECRET_KEY"
echo "Clé du Worker enregistrée. Faites maintenant tourner la clé secrète temporaire dans le Dashboard."
