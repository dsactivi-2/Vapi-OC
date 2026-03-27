#!/usr/bin/env bash
# =============================================================================
# 03-vapi-assistant.sh — Vapi Assistant aus Template erstellen
# =============================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

LOG_FILE="${LOG_FILE:-/tmp/vapi-openclaw-install.log}"
ENV_LOCAL="${ENV_LOCAL:-$(dirname "$(dirname "${BASH_SOURCE[0]}")")/.env.local}"
SCRIPT_DIR="${SCRIPT_DIR:-$(dirname "$(dirname "${BASH_SOURCE[0]}")")}"
DRY_RUN="${DRY_RUN:-false}"

log()      { echo -e "${CYAN}[ASSISTANT]${NC} $1" | tee -a "$LOG_FILE"; }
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
: "${OPENCLAW_URL:?OPENCLAW_URL muss gesetzt sein}"

# Template-Datei suchen: relativ zum install/-Verzeichnis oder im configs/-Verzeichnis
TEMPLATE_SEARCH_PATHS=(
  "${SCRIPT_DIR}/../configs/vapi-agent-config.json"
  "${SCRIPT_DIR}/configs/vapi-agent-config.json"
  "$(pwd)/configs/vapi-agent-config.json"
)

TEMPLATE_FILE=""
for path in "${TEMPLATE_SEARCH_PATHS[@]}"; do
  if [[ -f "$path" ]]; then
    TEMPLATE_FILE="$(cd "$(dirname "$path")" && pwd)/$(basename "$path")"
    break
  fi
done

if [[ -z "$TEMPLATE_FILE" ]]; then
  log_error "vapi-agent-config.json nicht gefunden. Gesuchte Pfade:"
  for path in "${TEMPLATE_SEARCH_PATHS[@]}"; do
    log_error "  - $path"
  done
  exit 1
fi

log "Template: $TEMPLATE_FILE"
log "OpenClaw URL: $OPENCLAW_URL"

# ----------------------------------------------------------------------------
# Idempotenz: Pruefe ob Assistant mit gleichem Namen existiert
# ----------------------------------------------------------------------------
ASSISTANT_NAME="Ava - Step2Job Callcenter"

if [[ "$DRY_RUN" != "true" ]]; then
  log "Pruefe vorhandene Assistants..."

  EXISTING_LIST=$(curl -s --max-time 15 \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    "https://api.vapi.ai/assistant" 2>>"$LOG_FILE" || echo "[]")

  echo "Existing assistants response:" >> "$LOG_FILE"
  echo "$EXISTING_LIST" >> "$LOG_FILE"

  EXISTING_ID=$(echo "$EXISTING_LIST" | jq -r \
    --arg name "$ASSISTANT_NAME" \
    '.[] | select(.name == $name) | .id' \
    2>/dev/null | head -1 || true)

  if [[ -n "$EXISTING_ID" ]]; then
    log_warn "Assistant '${ASSISTANT_NAME}' bereits vorhanden: ${EXISTING_ID}"
    log_warn "Ueberspringe Erstellung."

    # OpenClaw URL im existierenden Assistant aktualisieren falls abweichend
    CURRENT_URL=$(echo "$EXISTING_LIST" | jq -r \
      --arg name "$ASSISTANT_NAME" \
      '.[] | select(.name == $name) | .model.url' \
      2>/dev/null | head -1 || true)

    EXPECTED_URL="${OPENCLAW_URL%/v1}/v1/chat/completions"
    if [[ "$CURRENT_URL" != "$EXPECTED_URL" ]]; then
      log "Aktualisiere OpenClaw URL im bestehenden Assistant..."
      UPDATE_PAYLOAD=$(jq -n --arg url "$EXPECTED_URL" \
        '{"model": {"url": $url}}')

      UPDATE_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 15 \
        -X PATCH "https://api.vapi.ai/assistant/${EXISTING_ID}" \
        -H "Authorization: Bearer ${VAPI_API_KEY}" \
        -H "Content-Type: application/json" \
        -d "$UPDATE_PAYLOAD")

      if [[ "$UPDATE_CODE" -ge 200 && "$UPDATE_CODE" -lt 300 ]]; then
        log_ok "OpenClaw URL aktualisiert"
      else
        log_warn "URL-Update fehlgeschlagen (HTTP $UPDATE_CODE) — verwende existierenden Assistant"
      fi
    fi

    save_local "VAPI_ASSISTANT_ID" "$EXISTING_ID"
    log_ok "VAPI_ASSISTANT_ID=${EXISTING_ID}"
    exit 0
  fi
fi

# ----------------------------------------------------------------------------
# Template laden und Placeholder ersetzen
# ----------------------------------------------------------------------------
# OpenClaw URL: entfernt /v1 Suffix wenn vorhanden, da Template /v1/chat/completions anhaengt
OPENCLAW_BASE_URL="${OPENCLAW_URL%/v1}"

# JSON laden und OPENCLAW_URL_PLACEHOLDER ersetzen
PAYLOAD=$(jq \
  --arg ocurl "${OPENCLAW_BASE_URL}" \
  'walk(if type == "string" then gsub("OPENCLAW_URL_PLACEHOLDER"; $ocurl) else . end)' \
  "$TEMPLATE_FILE" 2>/dev/null)

if [[ -z "$PAYLOAD" ]]; then
  log_error "Template konnte nicht geladen oder verarbeitet werden: $TEMPLATE_FILE"
  exit 1
fi

# ElevenLabs API Key einsetzen falls vorhanden
if [[ -n "${ELEVENLABS_API_KEY:-}" ]]; then
  PAYLOAD=$(echo "$PAYLOAD" | jq \
    --arg key "$ELEVENLABS_API_KEY" \
    'if .voice.provider == "11labs" then .voice += {"apiKey": $key} else . end')
  log "ElevenLabs API Key eingesetzt"
fi

# JSON validieren
if ! echo "$PAYLOAD" | jq . > /dev/null 2>&1; then
  log_error "Verarbeitetes Assistant-Payload ist kein gueltiges JSON!"
  exit 1
fi

log "Payload validiert (JSON OK)"
log "Assistant Name: $(echo "$PAYLOAD" | jq -r '.name')"
log "LLM URL: $(echo "$PAYLOAD" | jq -r '.model.url')"

# ----------------------------------------------------------------------------
# API-Call
# ----------------------------------------------------------------------------
if [[ "$DRY_RUN" == "true" ]]; then
  echo -e "${YELLOW}[DRY-RUN]${NC} POST https://api.vapi.ai/assistant"
  echo "$PAYLOAD" | jq '{name, model: {url: .model.url, provider: .model.provider}}'
  ASSISTANT_ID="dry-run-assistant-id"
else
  RESPONSE=$(curl -s -w "\n__HTTP_CODE__%{http_code}" \
    --max-time 30 \
    -X POST "https://api.vapi.ai/assistant" \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    -H "Content-Type: application/json" \
    -d "$PAYLOAD" 2>>"$LOG_FILE")

  HTTP_CODE=$(echo "$RESPONSE" | grep '__HTTP_CODE__' | sed 's/__HTTP_CODE__//')
  BODY=$(echo "$RESPONSE" | sed '/__HTTP_CODE__/d')

  echo "POST /assistant Response (HTTP $HTTP_CODE):" >> "$LOG_FILE"
  echo "$BODY" >> "$LOG_FILE"

  if [[ "$HTTP_CODE" -lt 200 || "$HTTP_CODE" -ge 300 ]]; then
    log_error "Vapi API Fehler: HTTP $HTTP_CODE"
    log_error "Response: $BODY"

    if [[ "$HTTP_CODE" == "422" ]]; then
      log_error "Validierungsfehler. Pruefe vapi-agent-config.json auf korrekte Struktur."
      # Fehlerdetails ausgeben falls vorhanden
      ERROR_DETAILS=$(echo "$BODY" | jq -r '.message // .error // empty' 2>/dev/null || true)
      [[ -n "$ERROR_DETAILS" ]] && log_error "Details: $ERROR_DETAILS"
    fi
    exit 1
  fi

  ASSISTANT_ID=$(echo "$BODY" | jq -r '.id' 2>/dev/null || true)

  if [[ -z "$ASSISTANT_ID" || "$ASSISTANT_ID" == "null" ]]; then
    log_error "Assistant ID nicht in Response gefunden."
    log_error "Response: $BODY"
    exit 1
  fi

  # Verifikation
  VERIFY_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    "https://api.vapi.ai/assistant/${ASSISTANT_ID}")

  if [[ "$VERIFY_CODE" != "200" ]]; then
    log_error "Assistant Verifikation fehlgeschlagen: HTTP $VERIFY_CODE"
    exit 1
  fi

  CREATED_NAME=$(echo "$BODY" | jq -r '.name' 2>/dev/null || echo "unbekannt")
  log "Erstellter Assistant: $CREATED_NAME"
fi

# ----------------------------------------------------------------------------
# In .env.local speichern
# ----------------------------------------------------------------------------
save_local "VAPI_ASSISTANT_ID" "$ASSISTANT_ID"
log_ok "Assistant erstellt und verifiziert: $ASSISTANT_ID"
log_ok "Gespeichert in: $ENV_LOCAL"
