#!/usr/bin/env bash
# =============================================================================
# 02-vapi-phone-number.sh — Telefonnummer in Vapi registrieren
# =============================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

LOG_FILE="${LOG_FILE:-/tmp/vapi-openclaw-install.log}"
ENV_LOCAL="${ENV_LOCAL:-$(dirname "$(dirname "${BASH_SOURCE[0]}")")/.env.local}"
DRY_RUN="${DRY_RUN:-false}"

log()      { echo -e "${CYAN}[PHONE]${NC} $1" | tee -a "$LOG_FILE"; }
log_ok()   { echo -e "${GREEN}[OK]${NC} $1" | tee -a "$LOG_FILE"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1" | tee -a "$LOG_FILE"; }
log_error(){ echo -e "${RED}[ERROR]${NC} $1" | tee -a "$LOG_FILE" >&2; }

save_local() {
  local key="$1" value="$2"
  touch "$ENV_LOCAL"
  if grep -q "^${key}=" "$ENV_LOCAL" 2>/dev/null; then
    sed -i.bak "s|^${key}=.*|${key}=${value}|" "$ENV_LOCAL"
    rm -f "${ENV_LOCAL}.bak"
  else
    echo "${key}=${value}" >> "$ENV_LOCAL"
  fi
}

# Pflicht-Variablen pruefen
: "${VAPI_API_KEY:?VAPI_API_KEY muss gesetzt sein}"
: "${VAPI_CREDENTIAL_ID:?VAPI_CREDENTIAL_ID muss gesetzt sein (erst 01-vapi-credential.sh ausfuehren)}"
: "${PHONE_NUMBER:?PHONE_NUMBER muss gesetzt sein (E.164 Format, z.B. +4930...)}"

log "Registriere Telefonnummer in Vapi..."
log "  Nummer:        $PHONE_NUMBER"
log "  Credential ID: $VAPI_CREDENTIAL_ID"

# ----------------------------------------------------------------------------
# Idempotenz: Pruefe ob Nummer bereits registriert
# ----------------------------------------------------------------------------
if [[ "$DRY_RUN" != "true" ]]; then
  log "Pruefe vorhandene Phone Numbers..."

  EXISTING_LIST=$(curl -s --max-time 15 \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    "https://api.vapi.ai/phone-number" 2>>"$LOG_FILE" || echo "[]")

  echo "Existing phone numbers response:" >> "$LOG_FILE"
  echo "$EXISTING_LIST" >> "$LOG_FILE"

  # Pruefe ob gleiche Nummer (E.164) bereits registriert
  EXISTING_ID=$(echo "$EXISTING_LIST" | jq -r \
    --arg number "$PHONE_NUMBER" \
    '.[] | select(.number == $number) | .id' \
    2>/dev/null | head -1 || true)

  if [[ -n "$EXISTING_ID" ]]; then
    log_warn "Nummer ${PHONE_NUMBER} bereits registriert: ${EXISTING_ID}"
    log_warn "Ueberspringe — verwende existierende Phone Number ID."
    save_local "VAPI_PHONE_NUMBER_ID" "$EXISTING_ID"
    log_ok "VAPI_PHONE_NUMBER_ID=${EXISTING_ID}"
    exit 0
  fi
fi

# ----------------------------------------------------------------------------
# Phone Number Payload bauen
# ----------------------------------------------------------------------------
PAYLOAD=$(jq -n \
  --arg number "$PHONE_NUMBER" \
  --arg credId "$VAPI_CREDENTIAL_ID" \
  '{
    provider: "byo-phone-number",
    number: $number,
    credentialId: $credId,
    numberE164CheckEnabled: false
  }')

# JSON validieren
if ! echo "$PAYLOAD" | jq . > /dev/null 2>&1; then
  log_error "Phone Number Payload ist kein gueltiges JSON!"
  exit 1
fi

log "Payload validiert (JSON OK)"

# ----------------------------------------------------------------------------
# API-Call
# ----------------------------------------------------------------------------
if [[ "$DRY_RUN" == "true" ]]; then
  echo -e "${YELLOW}[DRY-RUN]${NC} POST https://api.vapi.ai/phone-number"
  echo "$PAYLOAD" | jq .
  PHONE_NUMBER_ID="dry-run-phone-number-id"
else
  RESPONSE=$(curl -s -w "\n__HTTP_CODE__%{http_code}" \
    --max-time 30 \
    -X POST "https://api.vapi.ai/phone-number" \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD" 2>>"$LOG_FILE")

  HTTP_CODE=$(echo "$RESPONSE" | grep '__HTTP_CODE__' | sed 's/__HTTP_CODE__//')
  BODY=$(echo "$RESPONSE" | sed '/__HTTP_CODE__/d')

  echo "POST /phone-number Response (HTTP $HTTP_CODE):" >> "$LOG_FILE"
  echo "$BODY" >> "$LOG_FILE"

  if [[ "$HTTP_CODE" -lt 200 || "$HTTP_CODE" -ge 300 ]]; then
    log_error "Vapi API Fehler: HTTP $HTTP_CODE"
    log_error "Response: $BODY"

    if [[ "$HTTP_CODE" == "422" ]]; then
      log_error "Pruefe: Telefonnummer im E.164-Format? Credential ID korrekt?"
      log_error "E.164-Beispiel: +4930123456789 (mit + und Laendervorwahl)"
    elif [[ "$HTTP_CODE" == "409" ]]; then
      log_error "Nummer moeglicherweise bereits registriert unter anderem Account."
    fi
    exit 1
  fi

  # ID extrahieren
  PHONE_NUMBER_ID=$(echo "$BODY" | jq -r '.id' 2>/dev/null || true)

  if [[ -z "$PHONE_NUMBER_ID" || "$PHONE_NUMBER_ID" == "null" ]]; then
    log_error "Phone Number ID nicht in Response gefunden."
    log_error "Response: $BODY"
    exit 1
  fi

  # Verifikation: GET /phone-number/:id
  VERIFY_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    "https://api.vapi.ai/phone-number/${PHONE_NUMBER_ID}")

  if [[ "$VERIFY_CODE" != "200" ]]; then
    log_error "Phone Number Verifikation fehlgeschlagen: HTTP $VERIFY_CODE fuer ID $PHONE_NUMBER_ID"
    exit 1
  fi

  # Tatsaechliche Nummer aus Antwort fuer Bestaetigung lesen
  REGISTERED_NUMBER=$(echo "$BODY" | jq -r '.number' 2>/dev/null || echo "unbekannt")
  log "Registrierte Nummer: $REGISTERED_NUMBER"
fi

# ----------------------------------------------------------------------------
# In .env.local speichern
# ----------------------------------------------------------------------------
save_local "VAPI_PHONE_NUMBER_ID" "$PHONE_NUMBER_ID"
log_ok "Phone Number registriert und verifiziert: $PHONE_NUMBER_ID"
log_ok "Gespeichert in: $ENV_LOCAL"
