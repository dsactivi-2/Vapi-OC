#!/usr/bin/env bash
# =============================================================================
# Vapi + OpenClaw AI-Callcenter — 1-Click Installer
# Step2Job GmbH — Outbound Call Stack
# =============================================================================
set -euo pipefail

# ----------------------------------------------------------------------------
# Trap & Cleanup
# ----------------------------------------------------------------------------
LOG_FILE="/tmp/vapi-openclaw-install.log"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_LOCAL="${SCRIPT_DIR}/.env.local"
DRY_RUN=false
SKIP_VERIFY=false

cleanup() {
  local exit_code=$?
  if [[ $exit_code -ne 0 ]]; then
    log_error "Installer abgebrochen (Exit-Code: $exit_code). Log: $LOG_FILE"
  fi
}
trap cleanup EXIT

# ----------------------------------------------------------------------------
# Farben
# ----------------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# ----------------------------------------------------------------------------
# Logging
# ----------------------------------------------------------------------------
log() {
  local msg="$1"
  echo -e "${BLUE}[INFO]${NC} ${msg}" | tee -a "$LOG_FILE"
}

log_ok() {
  local msg="$1"
  echo -e "${GREEN}[OK]${NC} ${msg}" | tee -a "$LOG_FILE"
}

log_warn() {
  local msg="$1"
  echo -e "${YELLOW}[WARN]${NC} ${msg}" | tee -a "$LOG_FILE"
}

log_error() {
  local msg="$1"
  echo -e "${RED}[ERROR]${NC} ${msg}" | tee -a "$LOG_FILE" >&2
}

log_step() {
  local step="$1"
  local msg="$2"
  echo -e "\n${BOLD}${CYAN}==[ Schritt ${step} ]==${NC} ${msg}" | tee -a "$LOG_FILE"
}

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
# Hilfsfunktionen
# ----------------------------------------------------------------------------
usage() {
  cat <<EOF
${BOLD}Vapi + OpenClaw AI-Callcenter Installer${NC}

Usage: $0 [OPTIONS]

OPTIONS:
  --dry-run       Zeigt alle API-Calls ohne sie auszufuehren
  --skip-verify   Ueberspringt End-to-End-Verifikation am Ende
  --help          Diese Hilfe

UMGEBUNGSVARIABLEN (alternativ interaktiv abfragen):
  VAPI_API_KEY          Vapi API Key
  PHONE_VARIANT         A (Sipgate) oder B (Telnyx)
  SIP_GATEWAY_IP        SIP Gateway IP (212.9.44.242 fuer Sipgate)
  SIP_AUTH_USER         SIP Benutzername
  PHONE_NUMBER          Telefonnummer (E.164, z.B. +4930...)
  OPENCLAW_URL          OpenClaw URL (default: http://127.0.0.1:18789/v1)
  ELEVENLABS_API_KEY    ElevenLabs API Key (optional)

BEISPIEL:
  # Interaktiv
  ./install.sh

  # Aus .env
  source .env && ./install.sh

  # Dry-Run (zeigt curl-Befehle)
  ./install.sh --dry-run

LOG: $LOG_FILE
EOF
  exit 0
}

validate_e164() {
  local number="$1"
  if [[ ! "$number" =~ ^\+[1-9][0-9]{6,14}$ ]]; then
    log_error "Telefonnummer muss im E.164-Format sein (z.B. +4930123456789). Erhalten: $number"
    return 1
  fi
}

# Wert aus .env.local laden oder leer
load_local() {
  local key="$1"
  if [[ -f "$ENV_LOCAL" ]]; then
    grep "^${key}=" "$ENV_LOCAL" 2>/dev/null | cut -d'=' -f2- | tr -d '"' || true
  fi
}

# Wert in .env.local speichern (idempotent)
save_local() {
  local key="$1"
  local value="$2"
  touch "$ENV_LOCAL"
  if grep -q "^${key}=" "$ENV_LOCAL" 2>/dev/null; then
    sed -i.bak "s|^${key}=.*|${key}=${value}|" "$ENV_LOCAL"
    rm -f "${ENV_LOCAL}.bak"
  else
    echo "${key}=${value}" >> "$ENV_LOCAL"
  fi
  log "Gespeichert: ${key}=***"
}

# API-Call mit Fehlerbehandlung
api_call() {
  local description="$1"
  shift
  local args=("$@")

  if [[ "$DRY_RUN" == "true" ]]; then
    echo -e "${YELLOW}[DRY-RUN]${NC} curl ${args[*]}" | tee -a "$LOG_FILE"
    echo '{"id":"dry-run-id","provider":"dry-run"}'
    return 0
  fi

  spinner_start "$description"
  local response http_code
  response=$(curl -s -w "\n__HTTP_CODE__%{http_code}" "${args[@]}" 2>>"$LOG_FILE") || {
    spinner_stop
    log_error "curl-Aufruf fehlgeschlagen fuer: $description"
    return 1
  }
  spinner_stop

  http_code=$(echo "$response" | grep '__HTTP_CODE__' | sed 's/__HTTP_CODE__//')
  local body
  body=$(echo "$response" | sed '/__HTTP_CODE__/d')

  echo "$body" >> "$LOG_FILE"

  if [[ "$http_code" -lt 200 || "$http_code" -ge 300 ]]; then
    log_error "API-Fehler bei '$description': HTTP $http_code"
    log_error "Response: $body"
    return 1
  fi

  echo "$body"
}

# ----------------------------------------------------------------------------
# Flags parsen
# ----------------------------------------------------------------------------
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true; log_warn "DRY-RUN Modus aktiv — keine API-Calls werden ausgefuehrt" ;;
    --skip-verify) SKIP_VERIFY=true ;;
    --help|-h) usage ;;
    *) log_warn "Unbekannter Parameter: $arg" ;;
  esac
done

# ----------------------------------------------------------------------------
# Banner
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo -e "${BOLD}${CYAN}" | tee -a "$LOG_FILE"
echo "╔══════════════════════════════════════════════════════════╗" | tee -a "$LOG_FILE"
echo "║      Vapi + OpenClaw AI-Callcenter Installer             ║" | tee -a "$LOG_FILE"
echo "║      Step2Job GmbH — Outbound Call Stack                 ║" | tee -a "$LOG_FILE"
echo "╚══════════════════════════════════════════════════════════╝" | tee -a "$LOG_FILE"
echo -e "${NC}" | tee -a "$LOG_FILE"
log "Log-Datei: $LOG_FILE"
log "Zeitstempel: $(date '+%Y-%m-%d %H:%M:%S')"

# ----------------------------------------------------------------------------
# Schritt 1: Preflight-Check
# ----------------------------------------------------------------------------
log_step "1" "Preflight-Checks"
"${SCRIPT_DIR}/setup/00-preflight.sh" || {
  log_error "Preflight-Checks fehlgeschlagen. Bitte Fehler beheben und neu starten."
  exit 1
}
log_ok "Preflight-Checks bestanden"

# ----------------------------------------------------------------------------
# Schritt 2: Konfiguration einlesen
# ----------------------------------------------------------------------------
log_step "2" "Konfiguration"

# VAPI_API_KEY
if [[ -z "${VAPI_API_KEY:-}" ]]; then
  echo -n "Vapi API Key (sk-...): "
  read -r VAPI_API_KEY
fi
[[ -z "$VAPI_API_KEY" ]] && { log_error "VAPI_API_KEY darf nicht leer sein."; exit 1; }

# PHONE_VARIANT
if [[ -z "${PHONE_VARIANT:-}" ]]; then
  echo -e "\nSIP-Variante waehlen:"
  echo "  A = Sipgate (sofort, bestehender Account)"
  echo "  B = Telnyx  (langfristig guenstiger)"
  echo -n "Variante [A/B]: "
  read -r PHONE_VARIANT
fi
PHONE_VARIANT="${PHONE_VARIANT^^}"
[[ "$PHONE_VARIANT" != "A" && "$PHONE_VARIANT" != "B" ]] && {
  log_error "PHONE_VARIANT muss A oder B sein. Erhalten: $PHONE_VARIANT"
  exit 1
}
log "Variante: $PHONE_VARIANT"

# SIP_GATEWAY_IP
if [[ -z "${SIP_GATEWAY_IP:-}" ]]; then
  if [[ "$PHONE_VARIANT" == "A" ]]; then
    local_default="212.9.44.242"
  else
    # Telnyx: IP per nslookup ermitteln
    local_default=$(nslookup sip.telnyx.com 2>/dev/null | awk '/^Address: / { print $2 }' | tail -1 || echo "")
    [[ -z "$local_default" ]] && local_default="TELNYX_SIP_IP"
  fi
  echo -n "SIP Gateway IP [${local_default}]: "
  read -r SIP_GATEWAY_IP
  SIP_GATEWAY_IP="${SIP_GATEWAY_IP:-$local_default}"
fi
[[ -z "$SIP_GATEWAY_IP" ]] && { log_error "SIP_GATEWAY_IP darf nicht leer sein."; exit 1; }

# SIP_AUTH_USER
if [[ -z "${SIP_AUTH_USER:-}" ]]; then
  echo -n "SIP Benutzername: "
  read -r SIP_AUTH_USER
fi
[[ -z "$SIP_AUTH_USER" ]] && { log_error "SIP_AUTH_USER darf nicht leer sein."; exit 1; }

# SIP_AUTH_PASS (sicher, kein Echo)
if [[ -z "${SIP_AUTH_PASS:-}" ]]; then
  echo -n "SIP Passwort (wird nicht angezeigt): "
  read -rs SIP_AUTH_PASS
  echo ""
fi
[[ -z "$SIP_AUTH_PASS" ]] && { log_error "SIP_AUTH_PASS darf nicht leer sein."; exit 1; }

# PHONE_NUMBER
if [[ -z "${PHONE_NUMBER:-}" ]]; then
  echo -n "Telefonnummer (E.164, z.B. +4930123456789): "
  read -r PHONE_NUMBER
fi
validate_e164 "$PHONE_NUMBER"

# OPENCLAW_URL
if [[ -z "${OPENCLAW_URL:-}" ]]; then
  echo -n "OpenClaw URL [http://127.0.0.1:18789/v1]: "
  read -r OPENCLAW_URL
  OPENCLAW_URL="${OPENCLAW_URL:-http://127.0.0.1:18789/v1}"
fi

# ELEVENLABS_API_KEY (optional)
if [[ -z "${ELEVENLABS_API_KEY:-}" ]]; then
  echo -n "ElevenLabs API Key (optional, Enter zum Ueberspringen): "
  read -r ELEVENLABS_API_KEY
fi

log_ok "Konfiguration vollstaendig"

# Werte exportieren fuer Sub-Scripts
export VAPI_API_KEY PHONE_VARIANT SIP_GATEWAY_IP SIP_AUTH_USER SIP_AUTH_PASS
export PHONE_NUMBER OPENCLAW_URL ELEVENLABS_API_KEY
export ENV_LOCAL SCRIPT_DIR DRY_RUN

# ----------------------------------------------------------------------------
# Schritt 3: Vapi Credential erstellen
# ----------------------------------------------------------------------------
log_step "3" "Vapi SIP Credential erstellen"

# Pruefen ob schon vorhanden
EXISTING_CREDENTIAL_ID="$(load_local "VAPI_CREDENTIAL_ID")"
if [[ -n "$EXISTING_CREDENTIAL_ID" && "$DRY_RUN" != "true" ]]; then
  # Verifikation ob noch gueltig
  spinner_start "Pruefe existierendes Credential..."
  CHECK=$(curl -s -o /dev/null -w "%{http_code}" \
    -H "Authorization: Bearer $VAPI_API_KEY" \
    "https://api.vapi.ai/credential/${EXISTING_CREDENTIAL_ID}")
  spinner_stop
  if [[ "$CHECK" == "200" ]]; then
    log_warn "Credential bereits vorhanden (${EXISTING_CREDENTIAL_ID}) — ueberspringe."
    VAPI_CREDENTIAL_ID="$EXISTING_CREDENTIAL_ID"
  else
    log "Gespeichertes Credential nicht mehr gueltig — erstelle neu."
    EXISTING_CREDENTIAL_ID=""
  fi
fi

if [[ -z "$EXISTING_CREDENTIAL_ID" ]]; then
  "${SCRIPT_DIR}/setup/01-vapi-credential.sh"
  VAPI_CREDENTIAL_ID="$(load_local "VAPI_CREDENTIAL_ID")"
  [[ -z "$VAPI_CREDENTIAL_ID" ]] && { log_error "VAPI_CREDENTIAL_ID konnte nicht gespeichert werden."; exit 1; }
fi
export VAPI_CREDENTIAL_ID
log_ok "Credential ID: $VAPI_CREDENTIAL_ID"

# ----------------------------------------------------------------------------
# Schritt 4: Vapi Phone Number registrieren
# ----------------------------------------------------------------------------
log_step "4" "Telefonnummer in Vapi registrieren"

EXISTING_PHONE_ID="$(load_local "VAPI_PHONE_NUMBER_ID")"
if [[ -n "$EXISTING_PHONE_ID" && "$DRY_RUN" != "true" ]]; then
  spinner_start "Pruefe existierende Phone Number..."
  CHECK=$(curl -s -o /dev/null -w "%{http_code}" \
    -H "Authorization: Bearer $VAPI_API_KEY" \
    "https://api.vapi.ai/phone-number/${EXISTING_PHONE_ID}")
  spinner_stop
  if [[ "$CHECK" == "200" ]]; then
    log_warn "Phone Number bereits registriert (${EXISTING_PHONE_ID}) — ueberspringe."
    VAPI_PHONE_NUMBER_ID="$EXISTING_PHONE_ID"
  else
    EXISTING_PHONE_ID=""
  fi
fi

if [[ -z "$EXISTING_PHONE_ID" ]]; then
  "${SCRIPT_DIR}/setup/02-vapi-phone-number.sh"
  VAPI_PHONE_NUMBER_ID="$(load_local "VAPI_PHONE_NUMBER_ID")"
  [[ -z "$VAPI_PHONE_NUMBER_ID" ]] && { log_error "VAPI_PHONE_NUMBER_ID konnte nicht gespeichert werden."; exit 1; }
fi
export VAPI_PHONE_NUMBER_ID
log_ok "Phone Number ID: $VAPI_PHONE_NUMBER_ID"

# ----------------------------------------------------------------------------
# Schritt 5: Vapi Assistant erstellen
# ----------------------------------------------------------------------------
log_step "5" "Vapi Assistant erstellen"

EXISTING_ASSISTANT_ID="$(load_local "VAPI_ASSISTANT_ID")"
if [[ -n "$EXISTING_ASSISTANT_ID" && "$DRY_RUN" != "true" ]]; then
  spinner_start "Pruefe existierenden Assistant..."
  CHECK=$(curl -s -o /dev/null -w "%{http_code}" \
    -H "Authorization: Bearer $VAPI_API_KEY" \
    "https://api.vapi.ai/assistant/${EXISTING_ASSISTANT_ID}")
  spinner_stop
  if [[ "$CHECK" == "200" ]]; then
    log_warn "Assistant bereits vorhanden (${EXISTING_ASSISTANT_ID}) — ueberspringe."
    VAPI_ASSISTANT_ID="$EXISTING_ASSISTANT_ID"
  else
    EXISTING_ASSISTANT_ID=""
  fi
fi

if [[ -z "$EXISTING_ASSISTANT_ID" ]]; then
  "${SCRIPT_DIR}/setup/03-vapi-assistant.sh"
  VAPI_ASSISTANT_ID="$(load_local "VAPI_ASSISTANT_ID")"
  [[ -z "$VAPI_ASSISTANT_ID" ]] && { log_error "VAPI_ASSISTANT_ID konnte nicht gespeichert werden."; exit 1; }
fi
export VAPI_ASSISTANT_ID
log_ok "Assistant ID: $VAPI_ASSISTANT_ID"

# ----------------------------------------------------------------------------
# Schritt 6: Verifikation
# ----------------------------------------------------------------------------
if [[ "$SKIP_VERIFY" != "true" ]]; then
  log_step "6" "End-to-End Verifikation"
  "${SCRIPT_DIR}/setup/04-verify.sh"
else
  log_warn "Verifikation uebersprungen (--skip-verify)"
fi

# ----------------------------------------------------------------------------
# Summary
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo -e "${BOLD}${GREEN}" | tee -a "$LOG_FILE"
echo "╔══════════════════════════════════════════════════════════╗" | tee -a "$LOG_FILE"
echo "║                  Setup abgeschlossen!                    ║" | tee -a "$LOG_FILE"
echo "╚══════════════════════════════════════════════════════════╝" | tee -a "$LOG_FILE"
echo -e "${NC}" | tee -a "$LOG_FILE"

echo -e "${BOLD}Gespeicherte IDs (.env.local):${NC}"
echo -e "  VAPI_CREDENTIAL_ID    = ${CYAN}${VAPI_CREDENTIAL_ID}${NC}"
echo -e "  VAPI_PHONE_NUMBER_ID  = ${CYAN}${VAPI_PHONE_NUMBER_ID}${NC}"
echo -e "  VAPI_ASSISTANT_ID     = ${CYAN}${VAPI_ASSISTANT_ID}${NC}"

echo ""
echo -e "${BOLD}Naechste Schritte:${NC}"
echo -e "  1. Ersten Test-Call starten:"
echo -e "     ${CYAN}./make-call.sh +49DEINHANDYNUMMER${NC}"
echo ""
echo -e "  2. Kampagne mit CSV-Leads starten:"
echo -e "     ${CYAN}python3 campaign.py leads.csv${NC}"
echo ""
echo -e "  3. Webhook Receiver starten (Anruf-Outcomes protokollieren):"
echo -e "     ${CYAN}pip3 install fastapi uvicorn && python3 webhook_receiver.py${NC}"
echo ""
echo -e "${BOLD}Log:${NC} $LOG_FILE"
echo -e "${BOLD}Config:${NC} $ENV_LOCAL"
