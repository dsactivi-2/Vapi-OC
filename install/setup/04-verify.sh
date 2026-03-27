#!/usr/bin/env bash
# =============================================================================
# 04-verify.sh — End-to-End Verifikation des gesamten Setups
# =============================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

LOG_FILE="${LOG_FILE:-/tmp/vapi-openclaw-install.log}"
ENV_LOCAL="${ENV_LOCAL:-$(dirname "$(dirname "${BASH_SOURCE[0]}")")/.env.local}"
DRY_RUN="${DRY_RUN:-false}"

PASS=0
FAIL=0
WARN=0

pass() {
  echo -e "  ${GREEN}[PASS]${NC} $1" | tee -a "$LOG_FILE"
  ((PASS++))
}

fail() {
  echo -e "  ${RED}[FAIL]${NC} $1" | tee -a "$LOG_FILE" >&2
  ((FAIL++))
}

warn() {
  echo -e "  ${YELLOW}[WARN]${NC} $1" | tee -a "$LOG_FILE"
  ((WARN++))
}

info() {
  echo -e "       ${CYAN}->$NC $1" | tee -a "$LOG_FILE"
}

# .env.local laden falls vorhanden
if [[ -f "$ENV_LOCAL" ]]; then
  # Variablen laden ohne potenzielle Sonderzeichen zu exportieren
  while IFS='=' read -r key value; do
    [[ "$key" =~ ^#.*$ ]] && continue
    [[ -z "$key" ]] && continue
    export "${key}=${value}" 2>/dev/null || true
  done < "$ENV_LOCAL"
fi

echo "" | tee -a "$LOG_FILE"
echo -e "${BOLD}--- End-to-End Verifikation ---${NC}" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"

# ----------------------------------------------------------------------------
# 1. .env.local Vollstaendigkeit
# ----------------------------------------------------------------------------
echo -e "${BOLD}[1] Gespeicherte Konfiguration:${NC}" | tee -a "$LOG_FILE"

for var in VAPI_API_KEY VAPI_CREDENTIAL_ID VAPI_PHONE_NUMBER_ID VAPI_ASSISTANT_ID; do
  val="${!var:-}"
  if [[ -n "$val" ]]; then
    DISPLAY="${val:0:12}..."
    pass "$var = $DISPLAY"
  else
    fail "$var nicht gesetzt in $ENV_LOCAL"
  fi
done

# ----------------------------------------------------------------------------
# 2. Vapi Credential
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo -e "${BOLD}[2] Vapi Credential:${NC}" | tee -a "$LOG_FILE"

if [[ -n "${VAPI_CREDENTIAL_ID:-}" && "$DRY_RUN" != "true" ]]; then
  RESPONSE=$(curl -s -w "\n__HTTP_CODE__%{http_code}" --max-time 10 \
    -H "Authorization: Bearer ${VAPI_API_KEY:-}" \
    "https://api.vapi.ai/credential/${VAPI_CREDENTIAL_ID}" 2>/dev/null || echo -e "\n__HTTP_CODE__000")

  HTTP_CODE=$(echo "$RESPONSE" | grep '__HTTP_CODE__' | sed 's/__HTTP_CODE__//')
  BODY=$(echo "$RESPONSE" | sed '/__HTTP_CODE__/d')

  if [[ "$HTTP_CODE" == "200" ]]; then
    PROVIDER=$(echo "$BODY" | jq -r '.provider' 2>/dev/null || echo "unbekannt")
    GATEWAY_IP=$(echo "$BODY" | jq -r '.gateways[0].ip // "unbekannt"' 2>/dev/null || echo "unbekannt")
    pass "Credential gefunden: provider=$PROVIDER, gateway=$GATEWAY_IP"
  elif [[ "$HTTP_CODE" == "000" ]]; then
    warn "Credential-Check fehlgeschlagen: Netzwerkfehler"
  else
    fail "Credential nicht gefunden: HTTP $HTTP_CODE (ID: $VAPI_CREDENTIAL_ID)"
  fi
elif [[ "$DRY_RUN" == "true" ]]; then
  warn "Dry-Run: Credential-Verifikation uebersprungen"
else
  fail "VAPI_CREDENTIAL_ID nicht gesetzt"
fi

# ----------------------------------------------------------------------------
# 3. Vapi Phone Number
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo -e "${BOLD}[3] Vapi Phone Number:${NC}" | tee -a "$LOG_FILE"

if [[ -n "${VAPI_PHONE_NUMBER_ID:-}" && "$DRY_RUN" != "true" ]]; then
  RESPONSE=$(curl -s -w "\n__HTTP_CODE__%{http_code}" --max-time 10 \
    -H "Authorization: Bearer ${VAPI_API_KEY:-}" \
    "https://api.vapi.ai/phone-number/${VAPI_PHONE_NUMBER_ID}" 2>/dev/null || echo -e "\n__HTTP_CODE__000")

  HTTP_CODE=$(echo "$RESPONSE" | grep '__HTTP_CODE__' | sed 's/__HTTP_CODE__//')
  BODY=$(echo "$RESPONSE" | sed '/__HTTP_CODE__/d')

  if [[ "$HTTP_CODE" == "200" ]]; then
    NUMBER=$(echo "$BODY" | jq -r '.number // "unbekannt"' 2>/dev/null || echo "unbekannt")
    PROVIDER=$(echo "$BODY" | jq -r '.provider // "unbekannt"' 2>/dev/null || echo "unbekannt")
    pass "Phone Number gefunden: number=$NUMBER, provider=$PROVIDER"
  elif [[ "$HTTP_CODE" == "000" ]]; then
    warn "Phone Number Check fehlgeschlagen: Netzwerkfehler"
  else
    fail "Phone Number nicht gefunden: HTTP $HTTP_CODE (ID: $VAPI_PHONE_NUMBER_ID)"
  fi
elif [[ "$DRY_RUN" == "true" ]]; then
  warn "Dry-Run: Phone Number Verifikation uebersprungen"
else
  fail "VAPI_PHONE_NUMBER_ID nicht gesetzt"
fi

# ----------------------------------------------------------------------------
# 4. Vapi Assistant
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo -e "${BOLD}[4] Vapi Assistant:${NC}" | tee -a "$LOG_FILE"

if [[ -n "${VAPI_ASSISTANT_ID:-}" && "$DRY_RUN" != "true" ]]; then
  RESPONSE=$(curl -s -w "\n__HTTP_CODE__%{http_code}" --max-time 10 \
    -H "Authorization: Bearer ${VAPI_API_KEY:-}" \
    "https://api.vapi.ai/assistant/${VAPI_ASSISTANT_ID}" 2>/dev/null || echo -e "\n__HTTP_CODE__000")

  HTTP_CODE=$(echo "$RESPONSE" | grep '__HTTP_CODE__' | sed 's/__HTTP_CODE__//')
  BODY=$(echo "$RESPONSE" | sed '/__HTTP_CODE__/d')

  if [[ "$HTTP_CODE" == "200" ]]; then
    NAME=$(echo "$BODY" | jq -r '.name // "unbekannt"' 2>/dev/null || echo "unbekannt")
    LLM_PROVIDER=$(echo "$BODY" | jq -r '.model.provider // "unbekannt"' 2>/dev/null || echo "unbekannt")
    LLM_URL=$(echo "$BODY" | jq -r '.model.url // "nicht gesetzt"' 2>/dev/null || echo "nicht gesetzt")
    VOICEMAIL=$(echo "$BODY" | jq -r '.voicemailDetection.provider // "nicht konfiguriert"' 2>/dev/null || echo "nicht konfiguriert")
    pass "Assistant gefunden: name=$NAME"
    info "LLM: provider=$LLM_PROVIDER, url=${LLM_URL:0:50}..."
    info "AMD/Voicemail Detection: $VOICEMAIL"

    # Pruefe ob OpenClaw URL gesetzt ist (kein Placeholder mehr)
    if echo "$LLM_URL" | grep -q "OPENCLAW_URL_PLACEHOLDER"; then
      fail "OpenClaw URL ist noch Placeholder — nicht korrekt ersetzt!"
    fi
  elif [[ "$HTTP_CODE" == "000" ]]; then
    warn "Assistant Check fehlgeschlagen: Netzwerkfehler"
  else
    fail "Assistant nicht gefunden: HTTP $HTTP_CODE (ID: $VAPI_ASSISTANT_ID)"
  fi
elif [[ "$DRY_RUN" == "true" ]]; then
  warn "Dry-Run: Assistant Verifikation uebersprungen"
else
  fail "VAPI_ASSISTANT_ID nicht gesetzt"
fi

# ----------------------------------------------------------------------------
# 5. OpenClaw Erreichbarkeit
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo -e "${BOLD}[5] OpenClaw:${NC}" | tee -a "$LOG_FILE"

OPENCLAW_CHECK="${OPENCLAW_URL:-http://127.0.0.1:18789/v1}"
OPENCLAW_BASE="${OPENCLAW_CHECK%/v1}"

HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 \
  "${OPENCLAW_BASE}/v1/models" 2>/dev/null || echo "000")

if [[ "$HTTP_CODE" == "200" ]]; then
  MODELS=$(curl -s --max-time 5 "${OPENCLAW_BASE}/v1/models" 2>/dev/null | \
    jq -r '.data[].id' 2>/dev/null | tr '\n' ', ' | sed 's/,$//' || echo "keine")
  pass "OpenClaw erreichbar: ${OPENCLAW_BASE}"
  info "Verfuegbare Modelle: $MODELS"
elif [[ "$HTTP_CODE" == "000" ]]; then
  warn "OpenClaw nicht erreichbar (Netzwerkfehler) — fuer Vapi-Anbindung muss OpenClaw oeffentlich erreichbar sein"
else
  warn "OpenClaw antwortet mit HTTP $HTTP_CODE: ${OPENCLAW_BASE}"
fi

# ----------------------------------------------------------------------------
# Zusammenfassung
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo -e "${BOLD}--- Verifikations-Ergebnis ---${NC}" | tee -a "$LOG_FILE"
echo -e "  ${GREEN}PASS: $PASS${NC}  ${RED}FAIL: $FAIL${NC}  ${YELLOW}WARN: $WARN${NC}" | tee -a "$LOG_FILE"
echo "" | tee -a "$LOG_FILE"

if [[ "$FAIL" -eq 0 ]]; then
  echo -e "${GREEN}${BOLD}Setup complete — bereit fuer ersten Anruf!${NC}" | tee -a "$LOG_FILE"
  echo "" | tee -a "$LOG_FILE"
  echo -e "Starte Test-Call:"
  echo -e "  ${CYAN}./make-call.sh +49DEINHANDYNUMMER${NC}"
  exit 0
else
  echo -e "${RED}${BOLD}$FAIL Verifikations-Fehler gefunden.${NC}" | tee -a "$LOG_FILE"
  echo -e "Pruefe Log fuer Details: ${LOG_FILE}" | tee -a "$LOG_FILE"
  exit 1
fi
