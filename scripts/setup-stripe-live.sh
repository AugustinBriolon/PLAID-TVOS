#!/bin/zsh
# Opens web subscriptions in Stripe live mode (ADR 0030), the way the sandbox is set up: products, the five prices with
# their lookup keys, the customer portal and the webhook. Then it stores the webhook secret and the key itself in the
# Worker with wrangler. The key is read hidden and never printed. Safe to run again: what exists is kept.
# Before running: activate the account and copy a live secret key (Developers → API keys).
set -eu
cd "$(dirname "$0")/../backend"

API="${STRIPE_API_BASE:-https://api.stripe.com/v1}"
WRANGLER="${WRANGLER:-npx wrangler}"
VERSION="2026-08-26.dahlia"
# Stays on the pages.dev host (ADR 0077): moving it would create a new endpoint with a new whsec_ secret.
WEBHOOK_URL="https://plaid-tv.pages.dev/api/billing/stripe/webhook"
EVENTS=(checkout.session.completed checkout.session.async_payment_succeeded checkout.session.async_payment_failed
  customer.subscription.created customer.subscription.updated customer.subscription.deleted
  invoice.paid invoice.payment_failed charge.refunded charge.dispute.created)

read -s "SETUP_KEY?Clé secrète Stripe du mode réel (sk_live_…) : "; echo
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

euros() { echo "$(($1 / 100)),$(printf '%02d' $(($1 % 100))) €"; }

# A price that already carries the lookup key is kept on whatever product it belongs to. When its amount differs from
# the web portal's, the script offers to replace it: a new price takes the lookup key over and the old one is archived,
# so new buyers pay the new amount and current subscribers keep theirs.
ensure_price() { # lookup key, product id, product name, amount in cents, interval or "once"
  local found
  found=$(stripe GET /prices -G --data-urlencode "lookup_keys[]=$1" --data-urlencode "active=true")
  if [ -n "$(printf '%s' "$found" | first_id)" ]; then
    local cents interval old product answer
    cents=$(printf '%s' "$found" | field unit_amount)
    interval=$(printf '%s' "$found" | field interval)
    if [ "$cents" = "$4" ]; then echo "Prix $1 : déjà là, $(euros $cents) ${interval:-une fois}"; return; fi
    read "answer?Prix $1 : $(euros $cents) au lieu de $(euros $4). Remplacer ? Les abonnés actuels gardent leur prix. (o/N) "
    if [[ "$answer" != [oO]* ]]; then echo "Prix $1 : gardé à $(euros $cents)"; return; fi
    old=$(printf '%s' "$found" | first_id)
    product=$(printf '%s' "$found" | field product)
    local replace=(--data-urlencode "product=$product" --data-urlencode "currency=eur" --data-urlencode "unit_amount=$4"
      --data-urlencode "lookup_key=$1" --data-urlencode "transfer_lookup_key=true")
    [ "$5" = once ] || replace+=(--data-urlencode "recurring[interval]=$5")
    stripe POST /prices "${replace[@]}" >/dev/null
    stripe POST "/prices/$old" --data-urlencode "active=false" >/dev/null
    echo "Prix $1 : remplacé par $(euros $4)"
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
# The App Store price, so web and App Store buyers pay the same (owner, 2026-12-09).
ensure_price plaid.ultra.lifetime plaid_ultra "Plaid Ultra" 14999 once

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
PORTAL+=(--data-urlencode "business_profile[privacy_policy_url]=https://plaidtv.com/privacy/"
  --data-urlencode "default_return_url=https://app.plaidtv.com/#compte")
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

# The Worker uses the same key: a full-access secret key, so it must live nowhere else.
printf '%s' "$SETUP_KEY" | eval "$WRANGLER secret put STRIPE_SECRET_KEY"
echo "Clé enregistrée dans le Worker : les abonnements web sont ouverts en mode réel."
