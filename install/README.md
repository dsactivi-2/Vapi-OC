# Vapi + OpenClaw AI-Callcenter — Installer

Automatisches Setup-Script fuer das Step2Job Outbound-Callcenter.
Der Installer erstellt alle Vapi-Ressourcen (SIP Credential, Telefonnummer, Assistant)
in einem Durchlauf und speichert die IDs in `.env.local`.

---

## Voraussetzungen

| Tool | Version | Installation |
|------|---------|--------------|
| `curl` | beliebig | `brew install curl` / `apt install curl` |
| `jq` | >= 1.6 | `brew install jq` / `apt install jq` |
| `python3` | >= 3.10 | `brew install python3` |
| OpenClaw | >= 2026.2.14 | `npm install -g openclaw@latest` |
| Node.js | >= 22 | `nvm install 22` |

**API Keys benoetigt:**
- Vapi API Key (https://vapi.ai -> Organization Settings -> API Keys)
- Sipgate oder Telnyx Account mit SIP-Zugangsdaten
- ElevenLabs API Key (optional, fuer hochwertige deutsche Stimme)

---

## Quick Start

**Schritt 1: Konfiguration vorbereiten**

```bash
cp .env.example .env.local
# Oeffne .env.local und befuelle VAPI_API_KEY, SIP_AUTH_USER, SIP_AUTH_PASS,
# PHONE_NUMBER, OPENCLAW_URL
```

**Schritt 2: Installer ausfuehren**

```bash
cd install/
# Interaktiv (empfohlen fuer ersten Start):
./install.sh

# Oder mit vorkonfigurierter .env.local:
source .env.local && ./install.sh

# Dry-Run (zeigt alle API-Calls ohne sie auszufuehren):
./install.sh --dry-run
```

**Schritt 3: Ersten Test-Anruf starten**

```bash
./make-call.sh +49DEINHANDYNUMMER
```

---

## Varianten-Uebersicht

| Kriterium | Variante A — Sipgate | Variante B — Telnyx |
|-----------|----------------------|---------------------|
| `PHONE_VARIANT` | `A` | `B` |
| `SIP_GATEWAY_IP` | `212.9.44.242` (fix) | IP via `nslookup sip.telnyx.com` |
| `SIP_AUTH_USER` | Sipgate SIP-ID (z.B. `12345678`) | Telnyx SIP Username |
| Onboarding | Sofort (Account vorhanden) | 1–3 Tage (KYC) |
| Kosten/Min (DE) | ~0,006 EUR | ~0,004 USD |
| Empfehlung | Schnellstart | Skalierung |

**Hinweis Sipgate:** Die Gateway-IP `212.9.44.242` ist eine IPv4-Adresse.
Vapi akzeptiert fuer BYO SIP Trunks **keinen Hostnamen**, nur IPv4.

---

## Kampagne mit CSV-Leads

```bash
# CSV vorbereiten (Header: phone,name,company)
cat leads.csv
# +4915123456789,Max Mustermann,Acme GmbH
# +4930987654321,Erika Muster,Beispiel AG

# Kampagne starten (5 Sekunden Delay zwischen Anrufen)
python3 campaign.py leads.csv

# Mit angepasstem Delay
python3 campaign.py leads.csv --delay 10

# Dry-Run (kein echter Anruf)
python3 campaign.py leads.csv --dry-run
```

Ergebnisse werden in `campaign_results_DATUM.csv` gespeichert,
Log in `campaign.log`.

---

## Installer-Schritte

Der `install.sh` fuehrt folgende Schritte aus:

1. **Preflight-Check** (`setup/00-preflight.sh`) — Prueft curl, jq, python3, OpenClaw
2. **Konfiguration einlesen** — Interaktiv oder aus ENV-Variablen
3. **Vapi Credential** (`setup/01-vapi-credential.sh`) — BYO SIP Trunk in Vapi anlegen
4. **Telefonnummer** (`setup/02-vapi-phone-number.sh`) — Nummer in Vapi registrieren
5. **Assistant** (`setup/03-vapi-assistant.sh`) — Ava-Agent mit OpenClaw als LLM
6. **Verifikation** (`setup/04-verify.sh`) — Alle Ressourcen auf Erreichbarkeit pruefen

Alle Schritte sind **idempotent** — mehrfaches Ausfuehren ist sicher.
Bereits vorhandene Ressourcen werden erkannt und uebersprungen.

Erstellte IDs werden in `.env.local` gespeichert:
- `VAPI_CREDENTIAL_ID`
- `VAPI_PHONE_NUMBER_ID`
- `VAPI_ASSISTANT_ID`

---

## Troubleshooting

**Problem: `VAPI_API_KEY ungueltig (HTTP 401)`**
- Pruefe den Key unter https://vapi.ai -> Organization Settings -> API Keys
- Stelle sicher, dass kein fuehrendes/nachfolgendes Leerzeichen im Key ist

**Problem: `HTTP 422 — Ungueltige Parameter` bei Credential-Erstellung**
- `SIP_GATEWAY_IP` muss eine IPv4-Adresse sein, kein Hostname
- Fuer Sipgate: `212.9.44.242` (unveraendert lassen)
- Fuer Telnyx: `nslookup sip.telnyx.com` ausfuehren und erste IP verwenden

**Problem: `OpenClaw nicht erreichbar` bei Verifikation**
- OpenClaw muss **oeffentlich** erreichbar sein, damit Vapi Anrufe weiterleiten kann
- Lokal: `ngrok http 18789` starten, dann die https-URL als `OPENCLAW_URL` setzen
- Produktion: Reverse Proxy (nginx/caddy) mit SSL konfigurieren

**Problem: `Phone Number bereits registriert (HTTP 409)`**
- Die Nummer ist moeglicherweise unter einem anderen Vapi-Account registriert
- Oder die Nummer wurde manuell im Vapi-Dashboard angelegt
- Loesung: Nummer im Vapi-Dashboard entfernen, dann erneut ausfuehren

**Problem: `python3 campaign.py` — `VAPI_ASSISTANT_ID nicht gesetzt`**
- `install.sh` muss zuerst erfolgreich abgeschlossen worden sein
- Pruefe ob `.env.local` die Variablen VAPI_ASSISTANT_ID und VAPI_PHONE_NUMBER_ID enthaelt
- Alternativ: `export VAPI_ASSISTANT_ID=asst_... && python3 campaign.py leads.csv`

---

## Dateistruktur

```
install/
├── install.sh              <- 1-Click Installer (Haupteinstiegspunkt)
├── .env.example            <- Konfigurationsvorlage (diese Datei kopieren als .env.local)
├── .env.local              <- Aktive Konfiguration + generierte IDs (NICHT in Git!)
├── make-call.sh            <- Einzelnen Anruf ausloesen
├── campaign.py             <- Kampagnen-Script fuer CSV-Leads
├── README.md               <- Diese Datei
└── setup/
    ├── 00-preflight.sh     <- System-Voraussetzungen pruefen
    ├── 01-vapi-credential.sh  <- BYO SIP Credential anlegen
    ├── 02-vapi-phone-number.sh  <- Telefonnummer registrieren
    ├── 03-vapi-assistant.sh  <- Ava-Assistant erstellen
    └── 04-verify.sh        <- End-to-End Verifikation
```

**Log-Datei:** `/tmp/vapi-openclaw-install.log`
