#!/usr/bin/env bash
# =============================================================================
# make-call.sh — Einzelnen Outbound-Anruf ueber Vapi ausloesen
# =============================================================================
# Usage: ./make-call.sh +49XXXXXXXXXX [ASSISTANT_ID]
#
# Die IDs werden aus .env.local geladen (nach erfolgreicher install.sh-Ausfuehrung).
# Optional koennen sie als ENV-Variablen uebergeben werden:
#   VAPI_API_KEY=sk-... VAPI_ASSISTANT_ID=asst-... ./make-call.sh +49...
# =============================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_LOCAL="${SCRIPT_DIR}/.env.local"

log()      { echo -e "${BLUE}[INFO]${NC} $1"; }
log_ok()   { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error(){ echo -e "${RED}[ERROR]${NC} $1" >&2; }

# ----------------------------------------------------------------------------
# Usage
# ----------------------------------------------------------------------------
usage() {
  cat <<EOF
${BOLD}make-call.sh${NC} — Einzelnen Outbound-Anruf starten

${BOLD}Usage:${NC}
  $0 +49XXXXXXXXXX
  $0 +49XXXXXXXXXX [ASSISTANT_ID]

${BOLD}Beispiele:${NC}
  $0 +4915123456789
  $0 +4930987654321 asst_custom123

${BOLD}Voraussetzungen:${NC}
  - install.sh wurde erfolgreich ausgefuehrt
  - .env.local enthaelt VAPI_API_KEY, VAPI_ASSISTANT_ID, VAPI_PHONE_NUMBER_ID
  - ODER Variablen als ENV uebergeben

${BOLD}Umgebungsvariablen (optional):${NC}
  VAPI_API_KEY          Vapi API Key
  VAPI_ASSISTANT_ID     Vapi Assistant ID
  VAPI_PHONE_NUMBER_ID  Vapi Phone Number ID
EOF
  exit 1
}

# ----------------------------------------------------------------------------
# Argumente pruefen
# ----------------------------------------------------------------------------
if [[ $# -lt 1 || "$1" == "--help" || "$1" == "-h" ]]; then
  usage
fi

TARGET_NUMBER="$1"
CUSTOM_ASSISTANT_ID="${2:-}"

# E.164 Validierung
if [[ ! "$TARGET_NUMBER" =~ ^\+[1-9][0-9]{6,14}$ ]]; then
  log_error "Telefonnummer muss im E.164-Format sein (z.B. +4915123456789). Erhalten: $TARGET_NUMBER"
  exit 1
fi

# ----------------------------------------------------------------------------
# .env.local laden
# ----------------------------------------------------------------------------
if [[ -f "$ENV_LOCAL" ]]; then
  while IFS='=' read -r key value; do
    [[ "$key" =~ ^#.*$ ]] && continue
    [[ -z "$key" ]] && continue
    # Nur setzen wenn noch nicht gesetzt (ENV-Variablen haben Vorrang)
    if [[ -z "${!key:-}" ]]; then
      export "${key}=${value}" 2>/dev/null || true
    fi
  done < "$ENV_LOCAL"
  log ".env.local geladen: $ENV_LOCAL"
else
  log_warn ".env.local nicht gefunden — erwarte ENV-Variablen"
fi

# ----------------------------------------------------------------------------
# Pflicht-Variablen pruefen
# ----------------------------------------------------------------------------
MISSING=()
[[ -z "${VAPI_API_KEY:-}" ]] && MISSING+=("VAPI_API_KEY")
[[ -z "${VAPI_PHONE_NUMBER_ID:-}" ]] && MISSING+=("VAPI_PHONE_NUMBER_ID")

# Assistant ID: Argument hat Vorrang, dann ENV, dann Fehler
if [[ -n "$CUSTOM_ASSISTANT_ID" ]]; then
  ASSISTANT_ID="$CUSTOM_ASSISTANT_ID"
elif [[ -n "${VAPI_ASSISTANT_ID:-}" ]]; then
  ASSISTANT_ID="$VAPI_ASSISTANT_ID"
else
  MISSING+=("VAPI_ASSISTANT_ID")
  ASSISTANT_ID=""
fi

if [[ ${#MISSING[@]} -gt 0 ]]; then
  log_error "Fehlende Konfiguration: ${MISSING[*]}"
  log_error "Fuehre zuerst './install.sh' aus oder setze ENV-Variablen."
  exit 1
fi

PHONE_NUMBER_ID="$VAPI_PHONE_NUMBER_ID"

# ----------------------------------------------------------------------------
# Call-Payload bauen
# ----------------------------------------------------------------------------
PAYLOAD=$(jq -n \
  --arg number "$TARGET_NUMBER" \
  --arg assistantId "$ASSISTANT_ID" \
  --arg phoneNumberId "$PHONE_NUMBER_ID" \
  '{
    type: "outboundPhoneCall",
    phoneNumber: {
      number: $number
    },
    assistantId: $assistantId,
    phoneNumberId: $phoneNumberId
  }')

# ----------------------------------------------------------------------------
# Ausgabe
# ----------------------------------------------------------------------------
echo ""
echo -e "${BOLD}Starte Anruf:${NC}"
echo -e "  Ziel:         ${CYAN}${TARGET_NUMBER}${NC}"
echo -e "  Assistant ID: ${CYAN}${ASSISTANT_ID:0:20}...${NC}"
echo -e "  Phone ID:     ${CYAN}${PHONE_NUMBER_ID:0:20}...${NC}"
echo ""

# ----------------------------------------------------------------------------
# Spinner
# ----------------------------------------------------------------------------
SPINNER_PID=""
spinner_start() {
  local msg="${1:-Bitte warten...}"
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  (
    local i=0
    while true; do
      printf "\r${CYAN}%s${NC} %s" "${frames[$((i % ${#frames[@]}))]}" "$msg"
      sleep 0.1
      ((i++))
    done
  ) &
  SPINNER_PID=$!
  disown "$SPINNER_PID"
}

spinner_stop() {
  if [[ -n "${SPINNER_PID:-}" ]]; then
    kill "$SPINNER_PID" 2>/dev/null || true
    SPINNER_PID=""
    printf "\r\033[K"
  fi
}

# ----------------------------------------------------------------------------
# API-Call
# ----------------------------------------------------------------------------
spinner_start "Anruf wird eingeleitet..."

RESPONSE=$(curl -s -w "\n__HTTP_CODE__%{http_code}" \
  --max-time 30 \
  -X POST "https://api.vapi.ai/call" \
  -H "Authorization: Bearer ${VAPI_API_KEY}" \
  -H "Content-Type: application/json" \
  -d "$PAYLOAD" 2>/dev/null)

spinner_stop

HTTP_CODE=$(echo "$RESPONSE" | grep '__HTTP_CODE__' | sed 's/__HTTP_CODE__//')
BODY=$(echo "$RESPONSE" | sed '/__HTTP_CODE__/d')

# ----------------------------------------------------------------------------
# Auswertung
# ----------------------------------------------------------------------------
if [[ "$HTTP_CODE" -lt 200 || "$HTTP_CODE" -ge 300 ]]; then
  log_error "Vapi API Fehler: HTTP $HTTP_CODE"

  ERROR_MSG=$(echo "$BODY" | jq -r '.message // .error // "Unbekannter Fehler"' 2>/dev/null || echo "$BODY")
  log_error "Details: $ERROR_MSG"

  case "$HTTP_CODE" in
    401|403)
      log_error "Pruefe VAPI_API_KEY — ungueltig oder fehlende Berechtigung."
      ;;
    422)
      log_error "Validierungsfehler. Pruefe: Telefonnummer im E.164-Format? VAPI_ASSISTANT_ID korrekt?"
      ;;
    429)
      log_error "Rate-Limit erreicht. Warte kurz und versuche es erneut."
      ;;
    404)
      log_error "Assistant oder Phone Number nicht gefunden. Pruefe IDs in .env.local."
      ;;
  esac
  exit 1
fi

# IDs aus Response extrahieren
CALL_ID=$(echo "$BODY" | jq -r '.id // "unbekannt"' 2>/dev/null || echo "unbekannt")
CALL_STATUS=$(echo "$BODY" | jq -r '.status // "unbekannt"' 2>/dev/null || echo "unbekannt")
CALL_TYPE=$(echo "$BODY" | jq -r '.type // "unbekannt"' 2>/dev/null || echo "unbekannt")

echo -e "${GREEN}${BOLD}Anruf erfolgreich initiiert!${NC}"
echo ""
echo -e "  ${BOLD}Call ID:${NC}   ${CYAN}${CALL_ID}${NC}"
echo -e "  ${BOLD}Status:${NC}    ${CALL_STATUS}"
echo -e "  ${BOLD}Typ:${NC}       ${CALL_TYPE}"
echo ""
echo -e "Anruf-Details: ${BLUE}https://dashboard.vapi.ai/calls/${CALL_ID}${NC}"
