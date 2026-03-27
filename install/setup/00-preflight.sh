#!/usr/bin/env bash
# =============================================================================
# 00-preflight.sh — System-Voraussetzungen pruefen
# =============================================================================
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

LOG_FILE="${LOG_FILE:-/tmp/vapi-openclaw-install.log}"
ERRORS=0

pass() { echo -e "  ${GREEN}[PASS]${NC} $1" | tee -a "$LOG_FILE"; }
fail() { echo -e "  ${RED}[FAIL]${NC} $1" | tee -a "$LOG_FILE"; ((ERRORS++)); }
warn() { echo -e "  ${YELLOW}[WARN]${NC} $1" | tee -a "$LOG_FILE"; }
info() { echo -e "       $1" | tee -a "$LOG_FILE"; }

echo "" | tee -a "$LOG_FILE"
echo "--- Preflight-Checks ---" | tee -a "$LOG_FILE"

# ----------------------------------------------------------------------------
# 1. Betriebssystem
# ----------------------------------------------------------------------------
OS="$(uname -s)"
ARCH="$(uname -m)"
pass "Betriebssystem: $OS ($ARCH)"

# ----------------------------------------------------------------------------
# 2. OpenClaw
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo "OpenClaw:" | tee -a "$LOG_FILE"

if command -v openclaw &>/dev/null; then
  OC_VERSION_RAW=$(openclaw --version 2>&1 || true)
  # Version aus Ausgabe extrahieren (Format: x.y.z oder YYYY.M.D)
  OC_VERSION=$(echo "$OC_VERSION_RAW" | grep -oE '[0-9]{4}\.[0-9]+\.[0-9]+|[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)

  if [[ -z "$OC_VERSION" ]]; then
    warn "OpenClaw installiert, Version konnte nicht ermittelt werden: $OC_VERSION_RAW"
  else
    pass "OpenClaw installiert: $OC_VERSION"

    # Versionsvergleich: >= 2026.2.14
    MIN_MAJOR=2026; MIN_MINOR=2; MIN_PATCH=14
    IFS='.' read -r -a VER_PARTS <<< "$OC_VERSION"
    OC_MAJOR="${VER_PARTS[0]:-0}"
    OC_MINOR="${VER_PARTS[1]:-0}"
    OC_PATCH="${VER_PARTS[2]:-0}"

    if [[ "$OC_MAJOR" -gt "$MIN_MAJOR" ]] || \
       [[ "$OC_MAJOR" -eq "$MIN_MAJOR" && "$OC_MINOR" -gt "$MIN_MINOR" ]] || \
       [[ "$OC_MAJOR" -eq "$MIN_MAJOR" && "$OC_MINOR" -eq "$MIN_MINOR" && "$OC_PATCH" -ge "$MIN_PATCH" ]]; then
      pass "OpenClaw Version >= 2026.2.14 (CVE-2026-29606 gepatcht)"
    else
      fail "OpenClaw Version zu alt: $OC_VERSION (benoetigt >= 2026.2.14)"
      info "Upgrade: npm install -g openclaw@latest"
      info "SICHERHEITSHINWEIS: CVE-2026-29606 (CVSS 6.5) — Webhook Auth Bypass in aelteren Versionen!"
    fi
  fi
else
  fail "OpenClaw nicht gefunden (nicht installiert oder nicht im PATH)"
  info "Installation: npm install -g openclaw@latest"
fi

# OpenClaw Port 18789 pruefen
OPENCLAW_PORT="${OPENCLAW_URL:-http://127.0.0.1:18789/v1}"
OPENCLAW_BASE="${OPENCLAW_PORT%/v1}"
echo "" | tee -a "$LOG_FILE"
echo "OpenClaw Erreichbarkeit:" | tee -a "$LOG_FILE"

if curl -sf --max-time 3 "${OPENCLAW_BASE}/v1/models" > /dev/null 2>&1; then
  pass "OpenClaw API erreichbar: ${OPENCLAW_BASE}/v1/models"
else
  warn "OpenClaw API nicht erreichbar unter ${OPENCLAW_BASE}/v1/models"
  info "Stelle sicher, dass OpenClaw gestartet ist (openclaw start)"
fi

# Port 18789 frei oder belegt pruefen
if lsof -Pi :18789 -sTCP:LISTEN -t &>/dev/null; then
  PROCESS=$(lsof -Pi :18789 -sTCP:LISTEN | awk 'NR==2{print $1}' || true)
  pass "Port 18789 belegt von: ${PROCESS:-unbekannt} (OpenClaw laeuft)"
else
  warn "Port 18789 nicht belegt — OpenClaw moeglicherweise nicht gestartet"
fi

# ----------------------------------------------------------------------------
# 3. Node.js
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo "Node.js:" | tee -a "$LOG_FILE"

if command -v node &>/dev/null; then
  NODE_VERSION_RAW=$(node --version 2>&1)
  # v22.1.0 -> 22
  NODE_MAJOR=$(echo "$NODE_VERSION_RAW" | grep -oE '[0-9]+' | head -1)
  pass "Node.js installiert: $NODE_VERSION_RAW"
  if [[ "${NODE_MAJOR:-0}" -ge 22 ]]; then
    pass "Node.js Version >= 22"
  else
    fail "Node.js Version zu alt: $NODE_VERSION_RAW (benoetigt >= 22)"
    info "Upgrade: nvm install 22 && nvm use 22"
  fi
else
  fail "Node.js nicht gefunden"
  info "Installation: https://nodejs.org oder nvm install 22"
fi

# ----------------------------------------------------------------------------
# 4. Pflicht-Tools
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo "Pflicht-Tools:" | tee -a "$LOG_FILE"

for tool in curl jq python3; do
  if command -v "$tool" &>/dev/null; then
    VERSION=$("$tool" --version 2>&1 | head -1)
    pass "$tool: $VERSION"
  else
    fail "$tool nicht gefunden"
    case "$tool" in
      curl)    info "Installation: brew install curl  oder  apt install curl" ;;
      jq)      info "Installation: brew install jq    oder  apt install jq" ;;
      python3) info "Installation: brew install python3  oder  apt install python3" ;;
    esac
  fi
done

# Python-Version pruefen (>= 3.10)
if command -v python3 &>/dev/null; then
  PY_VERSION=$(python3 --version 2>&1 | grep -oE '[0-9]+\.[0-9]+' | head -1)
  PY_MAJOR=$(echo "$PY_VERSION" | cut -d. -f1)
  PY_MINOR=$(echo "$PY_VERSION" | cut -d. -f2)
  if [[ "$PY_MAJOR" -ge 3 && "$PY_MINOR" -ge 10 ]]; then
    pass "Python Version >= 3.10 ($PY_VERSION)"
  else
    fail "Python Version zu alt: $PY_VERSION (benoetigt >= 3.10)"
  fi
fi

# ----------------------------------------------------------------------------
# 5. VAPI_API_KEY validieren
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo "Vapi API Key:" | tee -a "$LOG_FILE"

if [[ -n "${VAPI_API_KEY:-}" ]]; then
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 \
    -H "Authorization: Bearer ${VAPI_API_KEY}" \
    "https://api.vapi.ai/assistant" 2>>"$LOG_FILE" || echo "000")

  if [[ "$HTTP_CODE" == "200" ]]; then
    pass "VAPI_API_KEY gueltig (HTTP 200)"
  elif [[ "$HTTP_CODE" == "401" || "$HTTP_CODE" == "403" ]]; then
    fail "VAPI_API_KEY ungueltig (HTTP $HTTP_CODE)"
    info "Pruefe: https://vapi.ai -> Organization Settings -> API Keys"
  elif [[ "$HTTP_CODE" == "000" ]]; then
    warn "Vapi API nicht erreichbar (Netzwerkfehler oder Timeout)"
  else
    warn "Vapi API antwortete mit HTTP $HTTP_CODE"
  fi
else
  warn "VAPI_API_KEY nicht gesetzt — wird interaktiv abgefragt"
fi

# ----------------------------------------------------------------------------
# 6. OPENCLAW_URL erreichbar
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
echo "OpenClaw Public URL:" | tee -a "$LOG_FILE"

if [[ -n "${OPENCLAW_URL:-}" ]]; then
  OC_CHECK_URL="${OPENCLAW_URL%/v1}/v1/models"
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$OC_CHECK_URL" 2>/dev/null || echo "000")
  if [[ "$HTTP_CODE" == "200" ]]; then
    pass "OPENCLAW_URL erreichbar: $OPENCLAW_URL"
  elif [[ "$HTTP_CODE" == "000" ]]; then
    warn "OPENCLAW_URL nicht erreichbar: $OPENCLAW_URL (kein Netzwerkzugriff oder nicht gestartet)"
    info "Fuer Vapi-Anbindung muss OpenClaw oeffentlich erreichbar sein (ngrok oder Reverse Proxy)"
  else
    warn "OPENCLAW_URL antwortet mit HTTP $HTTP_CODE: $OPENCLAW_URL"
  fi
else
  info "OPENCLAW_URL nicht gesetzt — default wird verwendet: http://127.0.0.1:18789/v1"
fi

# ----------------------------------------------------------------------------
# 7. Ergebnis
# ----------------------------------------------------------------------------
echo "" | tee -a "$LOG_FILE"
if [[ "$ERRORS" -eq 0 ]]; then
  echo -e "${GREEN}Preflight-Checks: alle bestanden${NC}" | tee -a "$LOG_FILE"
  exit 0
else
  echo -e "${RED}Preflight-Checks: $ERRORS Fehler gefunden — bitte beheben und neu starten${NC}" | tee -a "$LOG_FILE"
  exit 1
fi
