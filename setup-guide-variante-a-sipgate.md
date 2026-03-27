# Setup Guide — Variante A: Vapi + Sipgate BYO SIP Trunk

## Voraussetzungen

### Hardware / Netzwerk
- Mac/Linux mit macOS 12+ oder Ubuntu 22.04+
- Stabile Internetverbindung (mind. 10 Mbit/s Upload fuer parallele Anrufe)
- Statische IP oder DynDNS fuer Sipgate SIP-Registrierung (empfohlen)

### Software
- Python 3.10+ (`python3 --version`)
- curl, jq (`brew install curl jq` oder `apt install curl jq`)
- OpenClaw laeuft auf Port 18789 und ist erreichbar
- ngrok (fuer lokale Webhook-Entwicklung) oder dedizierter Webhook-Endpunkt

> ⚠️ Sicherheitshinweis: OpenClaw >= 2026.2.14 erforderlich
> CVE-2026-29606 (CVSS 6.5 MEDIUM): Webhook Auth Bypass in aelteren Versionen.
> Upgrade: `npm install -g openclaw@latest`
> Pruefen: `openclaw --version` (muss >= 2026.2.14 sein)
> Zusaetzlich: In openclaw.json sicherstellen dass `tunnel.allowNgrokFreeTierLoopbackBypass` NICHT auf `true` gesetzt ist.

### Accounts / Zugaenge
- Vapi.ai Account: https://vapi.ai (Free-Tier zum Testen genuegt)
- Sipgate Team Account mit:
  - Mindestens 1 deutsche Rufnummer
  - SIP-Zugangsdaten (SIP-ID, Passwort, Domain)
  - Freigeschaltete Auslandsgespaeche (falls BS-Nummern angerufen werden)
- Anthropic API Key (laeuft durch OpenClaw, wird in OpenClaw konfiguriert)

---

## Schritt 1: Sipgate SIP-Zugangsdaten ermitteln

### 1.1 Im Sipgate Portal

Navigiere zu: https://app.sipgate.com -> Einstellungen -> SIP-Clients

Erstelle einen neuen SIP-Client:
- Name: `vapi-callcenter`
- SIP-ID wird automatisch generiert (Format: `XXXXXXXX`)

Notiere dir:
```
SIP Username: XXXXXXXX@sipgate.de   (oder @sipgatebasic.de je nach Account)
SIP Password: [generiertes Passwort]
SIP Domain:   212.9.44.242
SIP Port:     5060
```

> Wichtig: Vapi-IPs `44.229.228.186` und `44.238.177.138` muessen im Sipgate-Portal unter Einstellungen -> IP-Whitelist eingetragen werden.

### 1.2 Rufnummer dem SIP-Client zuweisen

Im Sipgate-Portal: Nummern -> [Deine DE-Nummer] -> Weiterleitung -> SIP-Client `vapi-callcenter`

Verifikation: Ruf die Nummer vom Handy an — der SIP-Client sollte es empfangen.

```bash
# SIP-Erreichbarkeit testen (optional, erfordert sipsak)
sipsak -s sip:XXXXXXXX@212.9.44.242 -v
# Erwartete Ausgabe: "200 OK" oder REGISTER-Antwort
```

---

## Schritt 2: Vapi Account einrichten

### 2.1 Account erstellen

1. Gehe zu https://vapi.ai
2. Registriere mit Step2Job E-Mail-Adresse
3. Dashboard oeffnet sich nach Verifizierung

### 2.2 API Key generieren

Im Vapi Dashboard: Organization Settings -> API Keys -> Create New Key

```bash
# API Key in Umgebungsvariable setzen
export VAPI_API_KEY="sk-xxxxxxxxxxxxxxxxxxxxxxxx"

# Verifikation: API erreichbar
curl -s https://api.vapi.ai/assistant \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '.[] | .id' | head -3
# Erwartete Ausgabe: Leer-Array [] (noch keine Assistenten) oder vorhandene IDs
```

### 2.3 Billing einrichten

Vapi Dashboard -> Billing -> Add Payment Method

Vapi berechnet separate Posten:
- Vapi Platform Fee: 0.05 USD/min (alle Anrufe)
- Transport (wenn NICHT BYO SIP): Twilio-Kosten via Vapi
- Mit BYO SIP: Nur Vapi Platform Fee + eigene Sipgate-Kosten

---

## Schritt 3: Sipgate als BYO SIP Trunk in Vapi einrichten

### 3.1 SIP Trunk in Vapi anlegen (zweistufiger Prozess)

Die Einrichtung erfolgt in zwei Schritten: zuerst Credential anlegen, dann Telefonnummer registrieren.

**Schritt 3.1a: Credential erstellen**

```bash
CREDENTIAL_RESPONSE=$(curl -s -X POST https://api.vapi.ai/credential \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "provider": "byo-sip-trunk",
    "gateways": [{"ip": "212.9.44.242", "inboundEnabled": false}],
    "outboundAuthenticationPlan": {
      "authUsername": "<SIPGATE_USER>",
      "authPassword": "<SIPGATE_PASSWORT>"
    }
  }')

echo $CREDENTIAL_RESPONSE | jq '{id, provider}'
export VAPI_CREDENTIAL_ID=$(echo $CREDENTIAL_RESPONSE | jq -r '.id')
echo "Credential ID: $VAPI_CREDENTIAL_ID"
# Erwartete Ausgabe: {"id": "cred_xxxxxxxxx", "provider": "byo-sip-trunk"}
```

**Schritt 3.1b: Telefonnummer registrieren**

```bash
curl -X POST https://api.vapi.ai/phone-number \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{
    \"provider\": \"byo-phone-number\",
    \"number\": \"+49XXXXXXXXXXXX\",
    \"credentialId\": \"$VAPI_CREDENTIAL_ID\",
    \"numberE164CheckEnabled\": false
  }"
```

Erwartete Antwort:
```json
{
  "id": "pn_xxxxxxxxxxxxxxxxx",
  "provider": "byo-phone-number",
  "number": "+49XXXXXXXXXXXX",
  "createdAt": "2026-..."
}
```

Notiere die `id` — das ist deine `PHONE_NUMBER_ID`.

---

⚠️ Bekannte Sipgate+Vapi Kompatibilitaetsprobleme:
- Inbound 503-Fehler: Bei Routing-Konflikten moeglich. Loesung: Vapi-IPs whitelisten (Pflicht).
- Outbound 403-Fehler: Outbound-Berechtigung im Sipgate-Account pruefen (Einstellungen -> Telefonie -> Leitungen).
- Falls Probleme bestehen bleiben: Telnyx (Variante B) ist die stabilere Alternative.

### 3.2 SIP Trunk Verifikation

```bash
# Alle registrierten Telefonnummern anzeigen
curl -s https://api.vapi.ai/phone-number \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '.[] | {id, number, provider}'
# Erwartete Ausgabe: Sipgate-Nummer erscheint in der Liste mit provider: "byo-sip-trunk"
```

---

## Schritt 4: OpenClaw als Custom LLM Provider einrichten

### 4.1 OpenClaw Erreichbarkeit pruefen

```bash
# OpenClaw lokal erreichbar?
curl -s http://localhost:18789/v1/models | jq '.data[].id'
# Erwartete Ausgabe: Liste der verfuegbaren Modelle in OpenClaw (u.a. Ava)

# Test-Completion mit Ava
curl -s http://localhost:18789/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "openclaw/ava",
    "messages": [{"role": "user", "content": "Sag Hallo auf Deutsch."}],
    "max_tokens": 50
  }' | jq '.choices[0].message.content'
# Erwartete Ausgabe: Deutschsprachige Begruessen von Ava
```

### 4.2 OpenClaw fuer Vapi extern erreichbar machen

Vapi (US Cloud) muss OpenClaw (localhost:18789) erreichen koennen. Optionen:

**Option A: ngrok (Entwicklung/Test)**
```bash
# ngrok installieren: https://ngrok.com/download
ngrok http 18789
# Ausgabe: https://xxxx-xx-xx-xxx-xx.ngrok.io -> http://localhost:18789
# Notiere die HTTPS-URL als OPENCLAW_PUBLIC_URL
export OPENCLAW_PUBLIC_URL="https://xxxx-xx-xx-xxx-xx.ngrok.io"
```

**Option B: Reverse Proxy via VPS (Produktion)**
```bash
# Auf einem VPS (z.B. Hetzner, DigitalOcean) mit nginx:
# /etc/nginx/sites-enabled/openclaw-proxy.conf
server {
    listen 443 ssl;
    server_name openclaw.yourdomain.de;

    ssl_certificate /etc/letsencrypt/live/openclaw.yourdomain.de/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/openclaw.yourdomain.de/privkey.pem;

    location / {
        proxy_pass http://YOUR_MAC_IP:18789;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
# Sicherstellen: Mac-Firewall erlaubt eingehende Verbindungen auf 18789 von VPS-IP
export OPENCLAW_PUBLIC_URL="https://openclaw.yourdomain.de"
```

Verifikation von extern:
```bash
curl -s "$OPENCLAW_PUBLIC_URL/v1/models" | jq '.data[].id'
# Erwartete Ausgabe: Gleiche Modelle wie lokal
```

---

## Schritt 5: Vapi Agenten konfigurieren

### 5.1 Agenten-Konfiguration erstellen

Die vollstaendige Konfiguration liegt in `configs/vapi-agent-config.json`. Erstelle den Agenten:

```bash
# Umgebungsvariablen setzen
export OPENCLAW_PUBLIC_URL="https://deine-openclaw-url.de"
export VAPI_API_KEY="sk-xxxxxxxx"

# Agent erstellen
AGENT_RESPONSE=$(curl -s -X POST https://api.vapi.ai/assistant \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "$(cat configs/vapi-agent-config.json | \
    sed "s|OPENCLAW_URL_PLACEHOLDER|$OPENCLAW_PUBLIC_URL|g")")

echo $AGENT_RESPONSE | jq '{id: .id, name: .name}'
export VAPI_ASSISTANT_ID=$(echo $AGENT_RESPONSE | jq -r '.id')
echo "Assistant ID: $VAPI_ASSISTANT_ID"
# Erwartete Ausgabe: {"id": "asst_xxxxxxxxx", "name": "Ava - Step2Job Callcenter"}
```

### 5.2 System-Prompt anpassen

Der Prompt im `vapi-agent-config.json` ist als Template aufgebaut. Fuer Step2Job spezifisch anpassen:

Wichtige Prompt-Parameter:
- `{{lead_name}}` — wird per `metadata` beim Anruf befuellt
- `{{job_profile}}` — Stellenprofil aus dem Lead-Datensatz
- `{{language}}` — `de` oder `bs` (Bosnisch/Serbisch)
- `{{company_name}}` — Step2Job GmbH

### 5.3 Agenten-Erstellung verifizieren

```bash
curl -s "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '{id, name, model: .model.provider}'
# Erwartete Ausgabe: {"id": "asst_xxx", "name": "Ava...", "model": "custom-llm"}
```

---

## Schritt 6: AMD (Answering Machine Detection) konfigurieren

AMD (Answering Machine Detection) wird ueber `voicemailDetection` konfiguriert (das `transport`-Objekt ist seit April 2025 deprecated). Die Konfiguration in `configs/vapi-agent-config.json` enthaelt bereits:

```json
"voicemailDetection": {
  "provider": "vapi",
  "backoffPlan": {
    "startAtSeconds": 0.5,
    "frequencySeconds": 0.5,
    "maxRetries": 2
  },
  "beepMaxAwaitSeconds": 12
},
"voicemailMessage": "Guten Tag {{lead_name}}, hier ist Ava von Step2Job GmbH. Ich rufe wegen einer Stelle als {{job_profile}} an. Bitte rufen Sie uns zurueck. Vielen Dank."
```

Verifikation AMD-Konfiguration:
```bash
curl -s "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | \
  jq '.voicemailDetection.provider'
# Erwartete Ausgabe: "vapi"
```

---

## Schritt 7: Webhook Receiver einrichten

### 7.1 Webhook-Server starten

```bash
# Webhook-Empfaenger (einfache Python-Implementierung)
cat > webhook_receiver.py << 'PYEOF'
from fastapi import FastAPI, Request
import json
import os
from datetime import datetime

app = FastAPI()

@app.post("/vapi/webhook")
async def vapi_webhook(request: Request):
    data = await request.json()
    event_type = data.get("message", {}).get("type", "unknown")
    call_id = data.get("message", {}).get("call", {}).get("id", "unknown")

    # Outcome-Logging
    if event_type == "end-of-call-report":
        outcome = {
            "timestamp": datetime.utcnow().isoformat(),
            "call_id": call_id,
            "duration": data["message"].get("durationSeconds", 0),
            "ended_reason": data["message"].get("endedReason", "unknown"),
            "transcript": data["message"].get("transcript", ""),
            "summary": data["message"].get("summary", "")
        }
        with open(f"outcomes/{datetime.utcnow().date()}.jsonl", "a") as f:
            f.write(json.dumps(outcome, ensure_ascii=False) + "\n")
        print(f"[{event_type}] Call {call_id}: {outcome['ended_reason']}")
    else:
        print(f"[{event_type}] Call {call_id}")

    return {"status": "ok"}

if __name__ == "__main__":
    import uvicorn
    os.makedirs("outcomes", exist_ok=True)
    uvicorn.run(app, host="0.0.0.0", port=8080)
PYEOF

pip3 install fastapi uvicorn
python3 webhook_receiver.py &
echo "Webhook Receiver laeuft auf Port 8080"
```

### 7.2 Webhook URL in Vapi setzen

```bash
export WEBHOOK_URL="https://dein-ngrok-oder-server.de/vapi/webhook"

curl -X PATCH "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{\"serverUrl\": \"$WEBHOOK_URL\"}"
# Erwartete Ausgabe: Updated assistant object mit serverUrl
```

---

## Schritt 8: Outbound Campaign erstellen

### 8.1 Kampagnen-CSV vorbereiten

Format (Beispiel in `configs/vapi-campaign.csv`):

```csv
name,phone,job_profile,language,priority,notes
Marko Musterovic,+4915123456789,Lagerlogistik,de,high,Bereits vorqualifiziert
Amra Hasanovic,+38761987654,Produktionsmitarbeiter,bs,medium,Kaltakquise
Hans Meier,+4917698765432,Gabelstaplerfahrer,de,high,Rueckruf erbeten
```

### 8.2 Campaign Launcher Script

```bash
cat > campaign_launcher.py << 'PYEOF'
#!/usr/bin/env python3
"""
Step2Job Outbound Campaign Launcher
Startet automatische Anrufe via Vapi fuer alle Leads in der CSV.
"""
import csv
import requests
import time
import os
import json
from datetime import datetime

VAPI_API_KEY = os.environ["VAPI_API_KEY"]
VAPI_ASSISTANT_ID = os.environ["VAPI_ASSISTANT_ID"]
PHONE_NUMBER_ID = os.environ["VAPI_PHONE_NUMBER_ID"]

HEADERS = {
    "Authorization": f"Bearer {VAPI_API_KEY}",
    "Content-Type": "application/json"
}

def start_call(lead: dict) -> dict:
    payload = {
        "assistantId": VAPI_ASSISTANT_ID,
        "phoneNumberId": PHONE_NUMBER_ID,
        "customer": {
            "number": lead["phone"],
            "name": lead["name"]
        },
        "assistantOverrides": {
            "variableValues": {
                "lead_name": lead["name"],
                "job_profile": lead["job_profile"],
                "language": lead["language"],
                "notes": lead.get("notes", "")
            }
        }
    }
    response = requests.post(
        "https://api.vapi.ai/call",
        headers=HEADERS,
        json=payload,
        timeout=15
    )
    response.raise_for_status()
    return response.json()

def run_campaign(csv_file: str, delay_seconds: int = 5):
    """Startet Anrufe fuer alle Leads in der CSV. delay_seconds: Pause zwischen Anrufen."""
    with open(csv_file, newline="", encoding="utf-8") as f:
        leads = list(csv.DictReader(f))

    print(f"Kampagne gestartet: {len(leads)} Leads, Verzoegerung: {delay_seconds}s")

    for i, lead in enumerate(leads, 1):
        print(f"[{i}/{len(leads)}] Anrufe: {lead['name']} ({lead['phone']})")
        try:
            result = start_call(lead)
            call_id = result.get("id", "unknown")
            print(f"  -> Call gestartet: {call_id}")

            # Anruf-Log speichern
            with open("calls_log.jsonl", "a") as log:
                log.write(json.dumps({
                    "timestamp": datetime.utcnow().isoformat(),
                    "lead": lead,
                    "call_id": call_id
                }, ensure_ascii=False) + "\n")

        except requests.HTTPError as e:
            print(f"  -> FEHLER: {e.response.status_code} - {e.response.text}")
        except Exception as e:
            print(f"  -> FEHLER: {e}")

        if i < len(leads):
            time.sleep(delay_seconds)

    print(f"Kampagne abgeschlossen. Log: calls_log.jsonl")

if __name__ == "__main__":
    import sys
    csv_file = sys.argv[1] if len(sys.argv) > 1 else "configs/vapi-campaign.csv"
    delay = int(sys.argv[2]) if len(sys.argv) > 2 else 5
    run_campaign(csv_file, delay)
PYEOF

chmod +x campaign_launcher.py
pip3 install requests
echo "Campaign Launcher bereit"
```

### 8.3 Kampagne starten

```bash
# Umgebungsvariablen setzen (aus .env laden)
export $(grep -v '^#' .env | xargs)

# Testlauf mit 1 Lead
echo "name,phone,job_profile,language,priority,notes" > /tmp/test_lead.csv
echo "Test Kandidat,+49XXXXXXXXXXXX,Lagerlogistik,de,high,Test" >> /tmp/test_lead.csv
python3 campaign_launcher.py /tmp/test_lead.csv 10

# Verifikation: Anruf erscheint in Vapi Dashboard
curl -s https://api.vapi.ai/call \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '.[0] | {id, status, customer}'
# Erwartete Ausgabe: Letzter Anruf mit status: "queued" oder "ringing" oder "ended"
```

---

## Schritt 9: Test-Call durchfuehren

### 9.1 Manuellen Test-Call starten

```bash
# Direkt via API einen einzelnen Anruf starten
curl -X POST https://api.vapi.ai/call \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{
    \"assistantId\": \"$VAPI_ASSISTANT_ID\",
    \"phoneNumberId\": \"$VAPI_PHONE_NUMBER_ID\",
    \"customer\": {
      \"number\": \"+49DEINE_HANDYNUMMER\",
      \"name\": \"Test Kandidat\"
    },
    \"assistantOverrides\": {
      \"variableValues\": {
        \"lead_name\": \"Test Kandidat\",
        \"job_profile\": \"Lagerlogistik\",
        \"language\": \"de\"
      }
    }
  }" | jq '{id, status}'
```

### 9.2 Anruf-Status verfolgen

```bash
export TEST_CALL_ID="call_xxxxxxxxx"  # ID aus vorherigem Schritt

# Status pollen bis "ended"
watch -n 5 "curl -s https://api.vapi.ai/call/$TEST_CALL_ID \
  -H 'Authorization: Bearer $VAPI_API_KEY' | jq '{status, endedReason}'"
```

---

## Schritt 10: Gesamtsystem-Verifikation

Alle folgenden Checks muessen erfolgreich sein, bevor Produktions-Kampagnen gestartet werden.

```bash
#!/bin/bash
# verify_setup.sh — Vollstaendige System-Verifikation

echo "=== Vapi + Sipgate System-Verifikation ==="

# 1. OpenClaw erreichbar
echo -n "[1] OpenClaw lokal erreichbar: "
curl -sf http://localhost:18789/v1/models > /dev/null && echo "OK" || echo "FEHLER"

# 2. OpenClaw extern erreichbar (fuer Vapi)
echo -n "[2] OpenClaw extern erreichbar: "
curl -sf "$OPENCLAW_PUBLIC_URL/v1/models" > /dev/null && echo "OK" || echo "FEHLER"

# 3. Vapi API Key gueltig
echo -n "[3] Vapi API Key: "
STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
  -H "Authorization: Bearer $VAPI_API_KEY" https://api.vapi.ai/assistant)
[ "$STATUS" = "200" ] && echo "OK" || echo "FEHLER (HTTP $STATUS)"

# 4. Vapi Assistant vorhanden
echo -n "[4] Vapi Assistant konfiguriert: "
ASST=$(curl -sf "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq -r '.name')
[ -n "$ASST" ] && echo "OK ($ASST)" || echo "FEHLER"

# 5. Sipgate Phone Number in Vapi
echo -n "[5] Sipgate SIP Trunk in Vapi: "
PHONE=$(curl -sf "https://api.vapi.ai/phone-number/$VAPI_PHONE_NUMBER_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq -r '.number')
[ -n "$PHONE" ] && echo "OK ($PHONE)" || echo "FEHLER"

# 6. Webhook Receiver erreichbar
echo -n "[6] Webhook Receiver: "
curl -sf http://localhost:8080/docs > /dev/null && echo "OK" || echo "NICHT GESTARTET"

# 7. Python dependencies
echo -n "[7] Python dependencies: "
python3 -c "import requests, fastapi, uvicorn" 2>/dev/null && echo "OK" || echo "FEHLER (pip3 install requests fastapi uvicorn)"

echo "=== Verifikation abgeschlossen ==="
```

```bash
chmod +x verify_setup.sh
./verify_setup.sh
# Alle 7 Checks muessen "OK" zeigen
```
