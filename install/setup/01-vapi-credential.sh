#!/usr/bin/env bash
# =============================================================================
# 01-vapi-credential.sh — Vapi BYO SIP Trunk Credential erstellen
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

log()      { echo -e "${CYAN}[CREDENTIAL]${NC} $1" | tee -a "$LOG_FILE"; }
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
: "${SIP_GATEWAY_IP:?SIP_GATEWAY_IP muss gesetzt sein}"
: "${SIP_AUTH_USER:?SIP_AUTH_USER muss gesetzt sein}"
: "${SIP_AUTH_PASS:?SIP_AUTH_PASS muss gesetzt sein}"

log "Erstelle Vapi BYO SIP Trunk Credential..."
log "  Gateway IP:   $SIP_GATEWAY_IP"
log "  Auth User:    $SIP_AUTH_USER"

# ----------------------------------------------------------------------------
# Idempotenz: Pruefe ob Credential mit gleicher IP bereits existiert
# ----------------------------------------------------------------------------
if [[ "$DRY_RUN" != "true" ]]; then
  log "Pruefe vorhandene Credentials auf IP-Duplikat..."

  EXISTING_LIST=$(curl -s --max-time 15 \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    "https://api.vapi.ai/credential" 2>>"$LOG_FILE" || echo "[]")

  echo "Existing credentials response:" >> "$LOG_FILE"
  echo "$EXISTING_LIST" >> "$LOG_FILE"

  # Pruefe ob provider=byo-sip-trunk mit gleicher Gateway-IP existiert
  EXISTING_ID=$(echo "$EXISTING_LIST" | jq -r \
    --arg ip "$SIP_GATEWAY_IP" \
    '.[] | select(.provider == "byo-sip-trunk") | select(.gateways != null) | select(.gateways[].ip == $ip) | .id' \
    2>/dev/null | head -1 || true)

  if [[ -n "$EXISTING_ID" ]]; then
    log_warn "Credential mit Gateway IP ${SIP_GATEWAY_IP} existiert bereits: ${EXISTING_ID}"
    log_warn "Ueberspringe Credential-Erstellung — verwende existierendes."
    save_local "VAPI_CREDENTIAL_ID" "$EXISTING_ID"
    log_ok "VAPI_CREDENTIAL_ID=${EXISTING_ID}"
    exit 0
  fi
fi

# ----------------------------------------------------------------------------
# Credential-Payload bauen
# ----------------------------------------------------------------------------
PAYLOAD=$(jq -n \
  --arg ip "$SIP_GATEWAY_IP" \
  --arg user "$SIP_AUTH_USER" \
  --arg pass "$SIP_AUTH_PASS" \
  '{
    provider: "byo-sip-trunk",
    gateways: [{ ip: $ip, inboundEnabled: false }],
    outboundAuthenticationPlan: {
      authUsername: $user,
      authPassword: $pass
    }
  }')

# JSON validieren
if ! echo "$PAYLOAD" | jq . > /dev/null 2>&1; then
  log_error "Credential-Payload ist kein gueltiges JSON!"
  exit 1
fi

log "Payload validiert (JSON OK)"

# ----------------------------------------------------------------------------
# API-Call
# ----------------------------------------------------------------------------
if [[ "$DRY_RUN" == "true" ]]; then
  echo -e "${YELLOW}[DRY-RUN]${NC} POST https://api.vapi.ai/credential"
  echo "$PAYLOAD" | jq .
  CREDENTIAL_ID="dry-run-credential-id"
else
  RESPONSE=$(curl -s -w "\n__HTTP_CODE__%{http_code}" \
    --max-time 30 \
    -X POST "https://api.vapi.ai/credential" \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD" 2>>"$LOG_FILE")

  HTTP_CODE=$(echo "$RESPONSE" | grep '__HTTP_CODE__' | sed 's/__HTTP_CODE__//')
  BODY=$(echo "$RESPONSE" | sed '/__HTTP_CODE__/d')

  echo "POST /credential Response (HTTP $HTTP_CODE):" >> "$LOG_FILE"
  echo "$BODY" >> "$LOG_FILE"

  if [[ "$HTTP_CODE" -lt 200 || "$HTTP_CODE" -ge 300 ]]; then
    log_error "Vapi API Fehler: HTTP $HTTP_CODE"
    log_error "Response: $BODY"
    # Hilfreiche Fehlerhinweise
    if [[ "$HTTP_CODE" == "401" || "$HTTP_CODE" == "403" ]]; then
      log_error "VAPI_API_KEY ungueltig oder fehlende Berechtigung."
    elif [[ "$HTTP_CODE" == "422" ]]; then
      log_error "Ungueltige Parameter. Pruefe SIP_GATEWAY_IP (muss IPv4 sein, kein Hostname)."
    fi
    exit 1
  fi

  # ID aus Response extrahieren
  CREDENTIAL_ID=$(echo "$BODY" | jq -r '.id' 2>/dev/null || true)

  if [[ -z "$CREDENTIAL_ID" || "$CREDENTIAL_ID" == "null" ]]; then
    log_error "Credential ID nicht in Response gefunden."
    log_error "Response: $BODY"
    exit 1
  fi

  # Verifikation: GET /credential/:id
  VERIFY_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    "https://api.vapi.ai/credential/${CREDENTIAL_ID}")

  if [[ "$VERIFY_CODE" != "200" ]]; then
    log_error "Credential-Verifikation fehlgeschlagen: HTTP $VERIFY_CODE fuer ID $CREDENTIAL_ID"
    exit 1
  fi
fi

# ----------------------------------------------------------------------------
# In .env.local speichern
# ----------------------------------------------------------------------------
save_local "VAPI_CREDENTIAL_ID" "$CREDENTIAL_ID"
log_ok "Credential erstellt und verifiziert: $CREDENTIAL_ID"
log_ok "Gespeichert in: $ENV_LOCAL"
