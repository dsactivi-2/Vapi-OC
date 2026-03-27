# Runbook — Vapi + OpenClaw AI-Callcenter

## Voraussetzungen

> ⚠️ Sicherheitshinweis: OpenClaw >= 2026.2.14 erforderlich
> CVE-2026-29606 (CVSS 6.5 MEDIUM): Webhook Auth Bypass in aelteren Versionen.
> Upgrade: `npm install -g openclaw@latest`
> Pruefen: `openclaw --version` (muss >= 2026.2.14 sein)
> Zusaetzlich: In openclaw.json sicherstellen dass `tunnel.allowNgrokFreeTierLoopbackBypass` NICHT auf `true` gesetzt ist.

---

## Start / Stop / Restart

### System starten (vollstaendige Sequenz)

```bash
#!/bin/bash
# start_system.sh — Startet alle Komponenten des Callcenters

set -e

# 1. Umgebungsvariablen laden
if [ ! -f .env ]; then
  echo "FEHLER: .env nicht gefunden. Kopiere configs/.env.example nach .env und befuelle."
  exit 1
fi
export $(grep -v '^#' .env | xargs)
echo "[1/5] Umgebungsvariablen geladen"

# 2. OpenClaw Erreichbarkeit pruefen
if ! curl -sf http://localhost:18789/v1/models > /dev/null; then
  echo "FEHLER: OpenClaw nicht erreichbar auf Port 18789"
  echo "Starte OpenClaw manuell: [OpenClaw-Pfad]/openclaw start"
  exit 1
fi
echo "[2/5] OpenClaw laeuft"

# 3. Webhook Receiver starten (falls nicht schon aktiv)
if ! lsof -i :$WEBHOOK_PORT > /dev/null 2>&1; then
  mkdir -p outcomes logs
  nohup python3 webhook_receiver.py > logs/webhook.log 2>&1 &
  echo $! > .webhook.pid
  sleep 2
  if ! lsof -i :$WEBHOOK_PORT > /dev/null 2>&1; then
    echo "FEHLER: Webhook Receiver nicht gestartet. Siehe logs/webhook.log"
    exit 1
  fi
  echo "[3/5] Webhook Receiver gestartet (PID: $(cat .webhook.pid))"
else
  echo "[3/5] Webhook Receiver bereits aktiv"
fi

# 4. ngrok starten falls konfiguriert (nur Entwicklung)
if [ "${USE_NGROK:-false}" = "true" ]; then
  nohup ngrok http $OPENCLAW_LOCAL_PORT > logs/ngrok.log 2>&1 &
  echo $! > .ngrok.pid
  sleep 3
  NGROK_URL=$(curl -s http://localhost:4040/api/tunnels | python3 -c "import sys,json;print(json.load(sys.stdin)['tunnels'][0]['public_url'])")
  export OPENCLAW_PUBLIC_URL="$NGROK_URL"
  echo "[4/5] ngrok gestartet: $NGROK_URL"
  # Vapi Assistant URL aktualisieren
  curl -s -X PATCH "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
    -H "Authorization: Bearer $VAPI_API_KEY" \
    -H "Content-Type: application/json" \
    -d "{\"model\": {\"url\": \"$OPENCLAW_PUBLIC_URL/v1/chat/completions\"}}" > /dev/null
  echo "     Vapi Assistant URL aktualisiert: $OPENCLAW_PUBLIC_URL"
else
  echo "[4/5] ngrok uebersprungen (USE_NGROK=false)"
fi

# 5. Health-Check
echo "[5/5] System-Verifikation..."
./verify_setup.sh

echo ""
echo "System gestartet. Bereit fuer Kampagnen."
echo "Naechster Schritt: python3 campaign_launcher.py configs/vapi-campaign.csv"
```

```bash
chmod +x start_system.sh
./start_system.sh
```

### System stoppen

```bash
#!/bin/bash
# stop_system.sh

# Webhook Receiver beenden
if [ -f .webhook.pid ]; then
  kill $(cat .webhook.pid) 2>/dev/null && echo "Webhook Receiver gestoppt"
  rm .webhook.pid
fi

# ngrok beenden
if [ -f .ngrok.pid ]; then
  kill $(cat .ngrok.pid) 2>/dev/null && echo "ngrok gestoppt"
  rm .ngrok.pid
fi

# Laufende Kampagnen-Prozesse beenden
pkill -f campaign_launcher.py 2>/dev/null && echo "Campaign Launcher gestoppt" || echo "Kein Campaign Launcher aktiv"

echo "System gestoppt"
```

```bash
chmod +x stop_system.sh
./stop_system.sh
```

### Einzelne Komponente neu starten

```bash
# Nur Webhook Receiver neu starten
kill $(cat .webhook.pid) && rm .webhook.pid
nohup python3 webhook_receiver.py > logs/webhook.log 2>&1 &
echo $! > .webhook.pid
echo "Webhook Receiver neu gestartet (PID: $(cat .webhook.pid))"

# OpenClaw neu starten (Beispiel, Pfad anpassen)
# openclaw restart
# Dann Vapi-URL-Update falls ngrok-URL sich geaendert hat
```

---

## Kampagne starten

### Neue Kampagne vorbereiten

```bash
# 1. CSV validieren (alle Pflichtfelder vorhanden?)
python3 << 'EOF'
import csv, sys

required = ["name", "phone", "job_profile", "language", "priority"]
csv_file = "configs/vapi-campaign.csv"

with open(csv_file) as f:
    reader = csv.DictReader(f)
    headers = reader.fieldnames
    missing = [r for r in required if r not in headers]
    if missing:
        print(f"FEHLER: Fehlende Spalten: {missing}")
        sys.exit(1)

    errors = []
    for i, row in enumerate(reader, 2):
        if not row["phone"].startswith("+"):
            errors.append(f"Zeile {i}: Telefon nicht E.164-Format: {row['phone']}")
        if row["language"] not in ["de", "bs"]:
            errors.append(f"Zeile {i}: Ungueltige Sprache: {row['language']}")

    if errors:
        for e in errors:
            print(f"FEHLER: {e}")
        sys.exit(1)

    print(f"CSV valide. {i-1} Leads bereit.")
EOF
```

```bash
# 2. Kampagne starten (Standard-Delay 5 Sekunden zwischen Anrufen)
export $(grep -v '^#' .env | xargs)
python3 campaign_launcher.py configs/vapi-campaign.csv 5

# Kampagne mit hoeherer Kadenz (3 Sekunden, fuer Hochvolumen)
python3 campaign_launcher.py configs/vapi-campaign.csv 3

# Kampagne im Hintergrund
nohup python3 campaign_launcher.py configs/vapi-campaign.csv 5 > logs/campaign_$(date +%Y%m%d_%H%M).log 2>&1 &
echo "Kampagne im Hintergrund gestartet (PID: $!)"
```

### Kampagne pausieren / fortsetzen

```bash
# Laufenden Kampagnen-Prozess pausieren (SIGSTOP)
kill -STOP $(pgrep -f campaign_launcher.py)
echo "Kampagne pausiert"

# Fortsetzen (SIGCONT)
kill -CONT $(pgrep -f campaign_launcher.py)
echo "Kampagne fortgesetzt"

# Abbrechen
kill $(pgrep -f campaign_launcher.py)
echo "Kampagne abgebrochen"
```

---

## Logs abrufen

### Anruf-Log (alle initiierten Anrufe)

```bash
# Heutiges Anruf-Log
cat calls_log.jsonl | python3 -c "
import sys, json
for line in sys.stdin:
    d = json.loads(line)
    print(f\"{d['timestamp'][:19]}  {d['lead']['name']:<25} {d['lead']['phone']}  {d['call_id']}\")"

# Nur fehlgeschlagene Anrufe
cat calls_log.jsonl | python3 -c "
import sys, json
for line in sys.stdin:
    d = json.loads(line)
    if 'error' in d:
        print(f\"{d['timestamp'][:19]}  FEHLER: {d['lead']['name']}: {d['error']}\")"
```

### Outcomes-Log (Gespraeche + Ergebnisse)

```bash
# Heutige Outcomes
DATE=$(date +%Y-%m-%d)
if [ -f "outcomes/$DATE.jsonl" ]; then
  cat "outcomes/$DATE.jsonl" | python3 -c "
import sys, json
counts = {}
for line in sys.stdin:
    d = json.loads(line)
    outcome = d.get('ended_reason', 'unknown')
    counts[outcome] = counts.get(outcome, 0) + 1
    print(f\"{d['timestamp'][:19]}  {outcome:<20} {d['duration']}s  {d['call_id'][:20]}\")
print()
print('--- Zusammenfassung ---')
for k,v in sorted(counts.items()):
    print(f'{k}: {v}')
"
else
  echo "Keine Outcomes fuer heute ($DATE)"
fi
```

### Webhook-Log

```bash
# Live-Log des Webhook Receivers
tail -f logs/webhook.log

# Letzten 50 Events
tail -50 logs/webhook.log
```

### Vapi API Logs

```bash
# Letzte 10 Anrufe via Vapi API
curl -s "https://api.vapi.ai/call?limit=10" \
  -H "Authorization: Bearer $VAPI_API_KEY" | \
  jq '.[] | {id, status, endedReason, duration: .durationSeconds, phone: .customer.number}'

# Einzelnen Anruf mit vollstaendigem Transkript
export CALL_ID="call_xxxxxxxxx"
curl -s "https://api.vapi.ai/call/$CALL_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '{status, endedReason, transcript, analysis}'
```

---

## Health Checks

### Schnell-Check (alle Komponenten)

```bash
#!/bin/bash
# health_check.sh — Schneller Status aller Komponenten

echo "=== Health Check $(date) ==="

# OpenClaw
printf "OpenClaw (18789): "
curl -sf http://localhost:18789/v1/models > /dev/null && echo "OK" || echo "DOWN"

# Webhook Receiver
printf "Webhook Receiver ($WEBHOOK_PORT): "
lsof -i :${WEBHOOK_PORT:-8080} > /dev/null 2>&1 && echo "OK" || echo "DOWN"

# Vapi API
printf "Vapi API: "
STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
  -H "Authorization: Bearer $VAPI_API_KEY" https://api.vapi.ai/assistant)
[ "$STATUS" = "200" ] && echo "OK" || echo "DOWN (HTTP $STATUS)"

# Aktive Kampagnen
CAMPAIGNS=$(pgrep -f campaign_launcher.py | wc -l | tr -d ' ')
echo "Aktive Kampagnen-Prozesse: $CAMPAIGNS"

# Heutige Anruf-Statistik
DATE=$(date +%Y-%m-%d)
TOTAL_CALLS=$(cat calls_log.jsonl 2>/dev/null | grep "\"$DATE" | wc -l | tr -d ' ')
OUTCOMES=$(cat "outcomes/$DATE.jsonl" 2>/dev/null | wc -l | tr -d ' ')
echo "Anrufe heute: $TOTAL_CALLS initiiert, $OUTCOMES Outcomes"

echo "==============================="
```

```bash
chmod +x health_check.sh
# Einmalig ausfuehren:
./health_check.sh

# Alle 5 Minuten per cron:
# */5 * * * * cd /pfad/zu/callcenter && ./health_check.sh >> logs/health.log 2>&1
```

---

## Common Issues und Loesungen

### Problem: OpenClaw gibt 404 oder Connection Refused

```bash
# Diagnose
curl -v http://localhost:18789/v1/models

# Loesung 1: OpenClaw neu starten
# openclaw restart  # Befehl je nach Installation anpassen

# Loesung 2: Port pruefen
lsof -i :18789
# Falls kein Prozess: OpenClaw Konfiguration pruefen
```

### Problem: Vapi startet keinen Anruf (400/422 Fehler)

```bash
# Diagnose: Letzte API-Antwort pruefen
curl -v -X POST https://api.vapi.ai/call \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{\"assistantId\": \"$VAPI_ASSISTANT_ID\", \"phoneNumberId\": \"$VAPI_PHONE_NUMBER_ID\", \"customer\": {\"number\": \"+49TEST\"}}"

# Haeufige Ursachen:
# - assistantId ungueltig: curl https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID -H "Authorization: Bearer $VAPI_API_KEY"
# - phoneNumberId ungueltig: curl https://api.vapi.ai/phone-number/$VAPI_PHONE_NUMBER_ID -H "Authorization: Bearer $VAPI_API_KEY"
# - Telefonnummer nicht E.164: +49... Format pruefen
# - Vapi-Guthaben aufgebraucht: Dashboard -> Billing pruefen
```

### Problem: Anruf verbindet aber kein Audio / Ava antwortet nicht

```bash
# Diagnose: OpenClaw extern erreichbar?
curl -v "$OPENCLAW_PUBLIC_URL/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d '{"model": "openclaw/ava", "messages": [{"role": "user", "content": "test"}], "max_tokens": 10}'

# ngrok-URL abgelaufen? (ngrok Free: 2h Limit)
curl http://localhost:4040/api/tunnels | python3 -c "import sys,json;print(json.load(sys.stdin)['tunnels'][0]['public_url'])"

# Vapi Assistant Model-URL aktualisieren nach ngrok-Neustart:
NEW_NGROK_URL="https://NEU.ngrok.io"
curl -X PATCH "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{\"model\": {\"url\": \"$NEW_NGROK_URL/v1/chat/completions\"}}"
```

### Problem: Sipgate SIP-Trunk reagiert nicht

```bash
# SIP-Registrierung pruefen (Sipgate Portal -> SIP-Clients -> Status-Anzeige)
# Oder via SIP-Test-Call: Von anderer Leitung auf Sipgate-Nummer anrufen

# SIP-Credentials in Vapi aktualisieren:
curl -X PATCH "https://api.vapi.ai/phone-number/$VAPI_PHONE_NUMBER_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{\"sipPass\": \"NEUES_SIPGATE_PASSWORT\"}"
```

### Problem: AMD erkennt Mensch als Voicemail

```bash
# AMD / Voicemail Detection konfigurieren (aktuelles Schema — transport ist deprecated seit April 2025)
curl -X PATCH "https://api.vapi.ai/assistant/$ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "voicemailDetection": {
      "provider": "vapi",
      "backoffPlan": {
        "startAtSeconds": 0.5,
        "frequencySeconds": 2.5,
        "maxRetries": 2
      },
      "beepMaxAwaitSeconds": 12
    },
    "voicemailMessage": "Guten Tag {{lead_name}}, hier ist Ava von Step2Job GmbH. Bitte rufen Sie uns zurück."
  }'
```

### Problem: Webhooks kommen nicht an

```bash
# Lokal pruefen ob Webhook-Port erreichbar ist
curl -X POST http://localhost:$WEBHOOK_PORT/vapi/webhook \
  -H "Content-Type: application/json" \
  -d '{"message": {"type": "test"}}'
# Erwartete Ausgabe: {"status": "ok"}

# Webhook URL in Vapi pruefen
curl -s "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '.serverUrl'

# ngrok aktiv? Webhook-URL in Vapi auf aktuelle ngrok-URL zeigen?
```

### Problem: Hohe Kosten / viele fehlgeschlagene Anrufe

```bash
# Statistik letzter 100 Anrufe
curl -s "https://api.vapi.ai/call?limit=100" \
  -H "Authorization: Bearer $VAPI_API_KEY" | \
  python3 -c "
import sys, json
data = json.load(sys.stdin)
reasons = {}
for c in data:
    r = c.get('endedReason', 'unknown')
    reasons[r] = reasons.get(r, 0) + 1
for k,v in sorted(reasons.items(), key=lambda x: -x[1]):
    print(f'{k}: {v}')
"
# Wenn viele 'pipeline-error' oder 'voicemail': CSV-Qualitaet pruefen
# Wenn viele 'customer-busy': Tageszeit fuer Anrufe optimieren (10-12, 14-17 Uhr)
```

---

## Kosten-Monitoring

```bash
# Vapi Nutzungsstatistik (Minuten + Kosten)
curl -s "https://api.vapi.ai/analytics" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq .

# Tagesstatistik aus lokalem Log
python3 << 'EOF'
import json, os
from datetime import datetime

today = datetime.now().strftime("%Y-%m-%d")
outcomes_file = f"outcomes/{today}.jsonl"

if not os.path.exists(outcomes_file):
    print("Keine Outcomes fuer heute")
    exit()

total_seconds = 0
count = 0
outcomes = {}

with open(outcomes_file) as f:
    for line in f:
        d = json.loads(line)
        total_seconds += d.get("duration", 0)
        count += 1
        r = d.get("ended_reason", "unknown")
        outcomes[r] = outcomes.get(r, 0) + 1

minutes = total_seconds / 60

# Kosten-Schaetzung (anpassen je nach aktivem Provider)
vapi_cost = minutes * 0.05  # 0.05 USD/min Vapi
sipgate_cost = minutes * 0.006  # 0.006 EUR/min Sipgate DE
telnyx_cost = minutes * 0.004   # 0.004 USD/min Telnyx DE

print(f"=== Tagesstatistik {today} ===")
print(f"Anrufe gesamt: {count}")
print(f"Gesamtdauer: {minutes:.1f} Minuten ({total_seconds} Sekunden)")
print(f"Outcomes: {outcomes}")
print()
print(f"Kosten-Schaetzung:")
print(f"  Vapi Platform: {vapi_cost:.2f} USD")
print(f"  Sipgate (Var. A): {sipgate_cost:.2f} EUR")
print(f"  Telnyx (Var. B):  {telnyx_cost:.2f} USD")
EOF
```

---

## Backup und Datensicherung

```bash
# Heutiges Backup aller Outcomes und Logs
DATE=$(date +%Y%m%d)
BACKUP_DIR="backups/$DATE"
mkdir -p "$BACKUP_DIR"

cp -r outcomes/ "$BACKUP_DIR/" 2>/dev/null
cp calls_log.jsonl "$BACKUP_DIR/" 2>/dev/null
cp logs/ "$BACKUP_DIR/" -r 2>/dev/null

echo "Backup erstellt: $BACKUP_DIR"
ls -la "$BACKUP_DIR"

# Automatisches Backup per cron (taeglich 23:59)
# 59 23 * * * cd /pfad/zu/callcenter && DATE=$(date +%Y%m%d); mkdir -p backups/$DATE; cp -r outcomes/ calls_log.jsonl logs/ backups/$DATE/
```
