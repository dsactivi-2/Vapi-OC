# Setup Guide — Variante B: Vapi + Telnyx Elastic SIP

## Warum Telnyx?

Nach Vergleich von Telnyx, Plivo, Signalwire und Vonage ist **Telnyx** die empfohlene Alternative zu Twilio:

| Provider | Outbound DE ($/min) | DID DE ($/mo) | AMD nativ | EU-Infrastruktur | Support |
|----------|-------------------|---------------|-----------|-----------------|---------|
| Telnyx | ~0.0040 | ~1.00 | Ja (Texml) | Ja | 24/7 |
| Plivo | ~0.0065 | ~1.50 | Nein | Teilweise | Biz-Hours |
| Signalwire | ~0.0050 | ~1.00 | Via API | Nein (US-only) | Community |
| Vonage | ~0.0072 | ~1.90 | Ja | Ja | 24/7 |
| Twilio | ~0.0085 | ~1.15 | Ja | Ja | 24/7 |

Telnyx gewinnt: Guenstigste Outbound-Rate fuer DE, Tier-1 Carrier, DSGVO-konform, guter Support.

---

## Voraussetzungen

### Hardware / Netzwerk
- Mac/Linux mit macOS 12+ oder Ubuntu 22.04+
- Stabile Internetverbindung (mind. 10 Mbit/s Upload)
- Fuer Telnyx: Keine statische IP notwendig (SIP-Registrierung via Credentials)

### Software
- Python 3.10+ (`python3 --version`)
- curl, jq (`brew install curl jq`)
- OpenClaw laeuft auf Port 18789
- ngrok oder dedizierter Server fuer Webhooks

> ⚠️ Sicherheitshinweis: OpenClaw >= 2026.2.14 erforderlich
> CVE-2026-29606 (CVSS 6.5 MEDIUM): Webhook Auth Bypass in aelteren Versionen.
> Upgrade: `npm install -g openclaw@latest`
> Pruefen: `openclaw --version` (muss >= 2026.2.14 sein)
> Zusaetzlich: In openclaw.json sicherstellen dass `tunnel.allowNgrokFreeTierLoopbackBypass` NICHT auf `true` gesetzt ist.

### Accounts
- Telnyx Account: https://telnyx.com (Signup mit Unternehmens-E-Mail empfohlen)
  - KYC-Verifikation: 1-3 Werktage fuer DE-Nummern (Personalausweis/Handelsregister)
  - Startguthaben: 20 USD einzahlen
- Vapi.ai Account: https://vapi.ai

---

## Schritt 1: Telnyx Account einrichten

### 1.1 Account erstellen und KYC

1. Gehe zu https://telnyx.com/sign-up
2. Registriere mit firmlicher E-Mail (step2job.de Domain bevorzugt)
3. E-Mail-Verifikation abschliessen
4. KYC-Dokumente hochladen:
   - Handelsregisterauszug Step2Job GmbH
   - Personalausweis Geschaeftsfuehrer
5. Startguthaben einzahlen: Billing -> Add Funds -> 20 USD

### 1.2 API Key erstellen

Telnyx Portal -> Auth -> API Keys -> Create API Key

```bash
export TELNYX_API_KEY="KEYxxxxxxxxxxxxxxxxxxxxx"

# Verifikation
curl -s https://api.telnyx.com/v2/available_phone_numbers?filter[country_code]=DE&filter[features][]=voice \
  -H "Authorization: Bearer $TELNYX_API_KEY" | jq '.data[0] | {phone_number, features}'
# Erwartete Ausgabe: Verfuegbare DE-Nummern mit Voice-Feature
```

### 1.3 Deutsche Telefonnummer kaufen

```bash
# Verfuegbare DE-Nummern suchen
curl -s "https://api.telnyx.com/v2/available_phone_numbers?filter[country_code]=DE&filter[features][]=voice&filter[locality]=Frankfurt" \
  -H "Authorization: Bearer $TELNYX_API_KEY" | jq '.data[:5] | .[] | .phone_number'

# Nummer kaufen (ersetze +49691234567 mit gewuenschter Nummer)
curl -X POST https://api.telnyx.com/v2/phone_numbers \
  -H "Authorization: Bearer $TELNYX_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{"phone_number": "+49691234567"}' | jq '{id, phone_number, status}'

export TELNYX_PHONE_NUMBER="+49691234567"
export TELNYX_NUMBER_ID="xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
```

---

## Schritt 2: Telnyx SIP Trunk einrichten

### 2.1 SIP Connection erstellen

```bash
# SIP Trunk (Credential-based, keine IP-Whitelist notwendig)
TRUNK_RESPONSE=$(curl -X POST https://api.telnyx.com/v2/sip_connections \
  -H "Authorization: Bearer $TELNYX_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "connection_name": "step2job-vapi-trunk",
    "username": "step2job-vapi",
    "password": "SICHERES_PASSWORT_HIER",
    "sip_subdomain": "step2job-vapi",
    "sip_subdomain_receive_settings": "only_my_connections",
    "default_on_hold_comfort_noise_enabled": false,
    "dtmf_type": "RFC 2833",
    "encode_contact_header_enabled": false,
    "encrypted_media": "disabled",
    "onnet_t38_passthrough_enabled": false,
    "ios_push_credential_id": null,
    "android_push_credential_id": null
  }')

echo $TRUNK_RESPONSE | jq '{id: .data.id, username: .data.username, sip_host: "sip.telnyx.com"}'

export TELNYX_SIP_CONNECTION_ID=$(echo $TRUNK_RESPONSE | jq -r '.data.id')
export TELNYX_SIP_USERNAME="step2job-vapi"
export TELNYX_SIP_PASSWORD="SICHERES_PASSWORT_HIER"
```

SIP-Zugangsdaten fuer Vapi:
```
SIP Username: step2job-vapi
SIP Password: [gesetzt oben]
SIP Domain:   step2job-vapi.sip.telnyx.com
SIP Port:     5060 (oder 5061 fuer TLS)
```

> Hinweis: Ermittle Telnyx SIP-IP via `nslookup sip.telnyx.com` und trage die IPv4-Adresse in das `gateways`-Feld beim Credential-Erstellen ein.
> Telnyx ACL: Vapi-IPs `44.229.228.186` und `44.238.177.138` im Telnyx-Portal unter SIP Connections -> IP ACL whitelisten.

### 2.2 Telefonnummer dem SIP Trunk zuweisen

```bash
curl -X PATCH "https://api.telnyx.com/v2/phone_numbers/$TELNYX_NUMBER_ID" \
  -H "Authorization: Bearer $TELNYX_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{\"connection_id\": \"$TELNYX_SIP_CONNECTION_ID\"}" | jq '.data | {phone_number, status}'
# Erwartete Ausgabe: {"phone_number": "+49...", "status": "active"}
```

### 2.3 Telnyx SIP Trunk Verifikation

```bash
# Verbindung testen via SIP OPTIONS (erfordert sipsak)
sipsak -s "sip:$TELNYX_SIP_USERNAME@$TELNYX_SIP_USERNAME.sip.telnyx.com" \
  -u "$TELNYX_SIP_USERNAME" -p "$TELNYX_SIP_PASSWORD" -v
# Erwartete Ausgabe: 200 OK

# Alternativ: Telnyx Portal -> SIP Connections -> step2job-vapi-trunk -> Test Connection
```

---

## Schritt 3: Vapi Account einrichten

Identisch mit Variante A, Schritt 2. Falls bereits eingerichtet, diesen Schritt ueberspringen.

```bash
export VAPI_API_KEY="sk-xxxxxxxxxxxxxxxxxxxxxxxx"

curl -s https://api.vapi.ai/assistant \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq 'length'
# Erwartete Ausgabe: Anzahl vorhandener Assistenten (0 wenn neu)
```

---

## Schritt 4: Telnyx als BYO SIP Trunk in Vapi einrichten (zweistufiger Prozess)

**Schritt 4a: Credential erstellen**

```bash
# Zuerst Telnyx SIP-IP ermitteln
TELNYX_SIP_IP=$(nslookup sip.telnyx.com | awk '/^Address: / { print $2 }' | tail -1)
echo "Telnyx SIP IP: $TELNYX_SIP_IP"

CREDENTIAL_RESPONSE=$(curl -s -X POST https://api.vapi.ai/credential \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{
    \"provider\": \"byo-sip-trunk\",
    \"gateways\": [{\"ip\": \"$TELNYX_SIP_IP\", \"inboundEnabled\": false}],
    \"outboundAuthenticationPlan\": {
      \"authUsername\": \"$TELNYX_SIP_USERNAME\",
      \"authPassword\": \"$TELNYX_SIP_PASSWORD\"
    }
  }")

echo $CREDENTIAL_RESPONSE | jq '{id, provider}'
export VAPI_CREDENTIAL_ID=$(echo $CREDENTIAL_RESPONSE | jq -r '.id')
echo "Credential ID: $VAPI_CREDENTIAL_ID"
# Erwartete Ausgabe: {"id": "cred_xxxxxxxxx", "provider": "byo-sip-trunk"}
```

**Schritt 4b: Telefonnummer registrieren**

```bash
PHONE_RESPONSE=$(curl -s -X POST https://api.vapi.ai/phone-number \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{
    \"provider\": \"byo-phone-number\",
    \"number\": \"$TELNYX_PHONE_NUMBER\",
    \"credentialId\": \"$VAPI_CREDENTIAL_ID\",
    \"numberE164CheckEnabled\": false
  }")

echo $PHONE_RESPONSE | jq '{id, number, provider}'
export VAPI_PHONE_NUMBER_ID=$(echo $PHONE_RESPONSE | jq -r '.id')

# Verifikation
curl -s "https://api.vapi.ai/phone-number/$VAPI_PHONE_NUMBER_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '{id, number, provider}'
# Erwartete Ausgabe: {"id": "pn_xxx", "number": "+49...", "provider": "byo-phone-number"}
```

---

## Schritt 5: OpenClaw als Custom LLM Provider einrichten

Identisch mit Variante A, Schritt 4. Schritte:

```bash
# 1. Lokal pruefen
curl -sf http://localhost:18789/v1/models | jq '.data[].id'

# 2. Extern erreichbar machen (ngrok oder Reverse Proxy)
ngrok http 18789
export OPENCLAW_PUBLIC_URL="https://xxxx.ngrok.io"

# 3. Extern verifizieren
curl -s "$OPENCLAW_PUBLIC_URL/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d '{"model": "openclaw/ava", "messages": [{"role": "user", "content": "Kurzer Test"}], "max_tokens": 20}' | \
  jq '.choices[0].message.content'
# Erwartete Ausgabe: Kurze Antwort von Ava
```

---

## Schritt 6: Vapi Agent konfigurieren

```bash
AGENT_RESPONSE=$(curl -s -X POST https://api.vapi.ai/assistant \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "$(cat configs/vapi-agent-config.json | \
    sed "s|OPENCLAW_URL_PLACEHOLDER|$OPENCLAW_PUBLIC_URL|g")")

export VAPI_ASSISTANT_ID=$(echo $AGENT_RESPONSE | jq -r '.id')
echo "Assistant ID: $VAPI_ASSISTANT_ID"

# Verifikation
curl -s "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '{id, name, "llm_provider": .model.provider}'
# Erwartete Ausgabe: {"id": "asst_xxx", "name": "Ava...", "llm_provider": "custom-llm"}
```

---

## Schritt 7: AMD konfigurieren

Telnyx bietet nativ AMD auf SIP-Ebene. Bei Verwendung via Vapi wird jedoch Vapis eigene AMD-Engine genutzt (einfacher zu konfigurieren, ausreichend fuer die meisten Anwendungsfaelle). AMD wird ueber `voicemailDetection` konfiguriert (das `transport`-Objekt ist seit April 2025 deprecated).

```bash
# AMD-Einstellung im Agent ueberpruefen
curl -s "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | \
  jq '.voicemailDetection.provider'
# Erwartete Ausgabe: "vapi"

# Falls nicht gesetzt, aktualisieren:
curl -X PATCH "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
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
  }'
```

---

## Schritt 8: Webhook Receiver einrichten

Identisch mit Variante A, Schritt 7.

```bash
# Webhook Receiver starten
python3 webhook_receiver.py &

# Webhook URL in Vapi setzen
export WEBHOOK_URL="https://dein-server.de/vapi/webhook"
curl -X PATCH "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{\"serverUrl\": \"$WEBHOOK_URL\"}"

# Verifikation
curl -s "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '.serverUrl'
# Erwartete Ausgabe: "https://dein-server.de/vapi/webhook"
```

---

## Schritt 9: Campaign Launcher verwenden

Identisch mit Variante A, Schritt 8. Der Campaign Launcher ist provider-unabhaengig.

```bash
# .env laden
export $(grep -v '^#' .env | xargs)

# Test-Kampagne (1 Lead)
python3 campaign_launcher.py /tmp/test_lead.csv 10

# Status pruefen
curl -s https://api.vapi.ai/call \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq '.[0] | {id, status, endedReason}'
```

---

## Schritt 10: Test-Call und Gesamtverifikation

### 10.1 Test-Call starten

```bash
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

### 10.2 Vollstaendige System-Verifikation

```bash
#!/bin/bash
# verify_setup_telnyx.sh

echo "=== Vapi + Telnyx System-Verifikation ==="

echo -n "[1] OpenClaw lokal: "
curl -sf http://localhost:18789/v1/models > /dev/null && echo "OK" || echo "FEHLER"

echo -n "[2] OpenClaw extern: "
curl -sf "$OPENCLAW_PUBLIC_URL/v1/models" > /dev/null && echo "OK" || echo "FEHLER"

echo -n "[3] Telnyx API Key: "
STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
  -H "Authorization: Bearer $TELNYX_API_KEY" \
  "https://api.telnyx.com/v2/phone_numbers?filter[phone_number]=$TELNYX_PHONE_NUMBER")
[ "$STATUS" = "200" ] && echo "OK" || echo "FEHLER (HTTP $STATUS)"

echo -n "[4] Telnyx SIP Trunk: "
TRUNK=$(curl -sf "https://api.telnyx.com/v2/sip_connections/$TELNYX_SIP_CONNECTION_ID" \
  -H "Authorization: Bearer $TELNYX_API_KEY" | jq -r '.data.connection_name')
[ -n "$TRUNK" ] && echo "OK ($TRUNK)" || echo "FEHLER"

echo -n "[5] Vapi API Key: "
STATUS=$(curl -s -o /dev/null -w "%{http_code}" \
  -H "Authorization: Bearer $VAPI_API_KEY" https://api.vapi.ai/assistant)
[ "$STATUS" = "200" ] && echo "OK" || echo "FEHLER"

echo -n "[6] Vapi Assistant: "
ASST=$(curl -sf "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq -r '.name')
[ -n "$ASST" ] && echo "OK ($ASST)" || echo "FEHLER"

echo -n "[7] Vapi Phone Number: "
PHONE=$(curl -sf "https://api.vapi.ai/phone-number/$VAPI_PHONE_NUMBER_ID" \
  -H "Authorization: Bearer $VAPI_API_KEY" | jq -r '.number')
[ -n "$PHONE" ] && echo "OK ($PHONE)" || echo "FEHLER"

echo -n "[8] Webhook Receiver: "
curl -sf http://localhost:8080/docs > /dev/null && echo "OK" || echo "NICHT GESTARTET"

echo "=== Verifikation abgeschlossen ==="
```

```bash
chmod +x verify_setup_telnyx.sh
./verify_setup_telnyx.sh
# Alle 8 Checks muessen "OK" zeigen
```

---

## Telnyx-spezifische Vorteile nutzen

### CNAM fuer professionelle Caller-ID

```bash
# Caller-ID Name einstellen (erscheint auf dem Display des Angerufenen)
curl -X PATCH "https://api.telnyx.com/v2/phone_numbers/$TELNYX_NUMBER_ID" \
  -H "Authorization: Bearer $TELNYX_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{"caller_id_name": "Step2Job GmbH"}' | jq '.data | {phone_number, caller_id_name}'
```

### Mehrere Nummern fuer parallele Kampagnen

```bash
# Zweite Nummer kaufen fuer parallele Kampagne (z.B. fuer BS-Zielgruppe)
curl -X POST https://api.telnyx.com/v2/phone_numbers \
  -H "Authorization: Bearer $TELNYX_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{"phone_number": "+49ZWEITE_NUMMER"}' | jq '{id: .data.id, phone_number: .data.phone_number}'
```
