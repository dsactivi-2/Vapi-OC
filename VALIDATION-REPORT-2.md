# Validation Report 2 — Vapi+OpenClaw (Re-Validierung)
Datum: 2026-03-24

## Ergebnis: STILL NEEDS REVISION ⚠️

## Fix-Prüfung

| Fix | Status | Details |
|-----|--------|---------|
| K1 SIP 2-step | ✅ | Zweistufiger Prozess korrekt in beiden Varianten implementiert |
| K2 IPv4 | ✅ | Alle Sipgate-Referenzen auf 212.9.44.242, Whitelist-Hinweis vorhanden |
| K3 voicemailDetection | ⚠️ | config.json korrekt, aber Runbook enthält noch deprecated transport-Objekt |
| K4 CVE | ✅ | OpenClaw >= 2026.2.14 Anforderung in beiden Setup-Guides und Runbook dokumentiert |

---

## K1 — SIP 2-Step: BESTANDEN ✅

**Geprüfte Dateien:** `setup-guide-variante-a-sipgate.md` (Schritt 3.1), `setup-guide-variante-b-telnyx.md` (Schritt 4)

**Variante A (Sipgate):**
- Schritt 3.1a: `POST /credential` mit `"provider": "byo-sip-trunk"`, `"gateways": [{"ip": "212.9.44.242", "inboundEnabled": false}]` und `"outboundAuthenticationPlan": {"authUsername": ..., "authPassword": ...}` — korrekt
- Schritt 3.1b: `POST /phone-number` mit `"provider": "byo-phone-number"`, `"number"` und `"credentialId": "$VAPI_CREDENTIAL_ID"` — korrekt

**Variante B (Telnyx):**
- Schritt 4a: Identische Struktur, IP wird via `nslookup sip.telnyx.com` dynamisch ermittelt — korrekt
- Schritt 4b: `POST /phone-number` mit `"provider": "byo-phone-number"` und `"credentialId"` — korrekt

**Gegenprüfung via Vapi-Doku (https://docs.vapi.ai/advanced/sip/sip-trunk):** Felder stimmen exakt überein. Laut Doku sind `provider`, `gateways`, `outboundAuthenticationPlan` (für `/credential`) und `provider`, `number`, `credentialId` (für `/phone-number`) die erforderlichen Felder — alle vorhanden.

---

## K2 — Sipgate IPv4: BESTANDEN ✅

**Geprüfte Dateien:** `setup-guide-variante-a-sipgate.md`, `configs/.env.example`, `architecture.md`

- `setup-guide-variante-a-sipgate.md`: In Schritt 1.1 und im curl-Befehl (Schritt 3.1a) wird ausschliesslich `212.9.44.242` verwendet. Kein `sip.sipgate.de` mehr vorhanden.
- `configs/.env.example` Zeile 55: `SIPGATE_SIP_DOMAIN=212.9.44.242` — IPv4-Adresse korrekt gesetzt, mit Kommentar "IPv4, kein FQDN — Vapi erfordert IP-Adresse".
- `architecture.md` Komponentenliste Variante A: `SIP: 212.9.44.242:5060` — korrekt.
- Whitelist-Hinweis in `setup-guide-variante-a-sipgate.md` Schritt 1.1: Vapi-IPs `44.229.228.186` und `44.238.177.138` werden explizit genannt.

---

## K3 — voicemailDetection: TEILWEISE BESTANDEN ⚠️

**Geprüfte Dateien:** `configs/vapi-agent-config.json`, `runbook.md`

### config.json — KORREKT ✅
Das `transport`-Objekt ist vollständig entfernt. Die Datei enthält:
```json
"voicemailDetection": {
  "provider": "vapi",
  "backoffPlan": {
    "startAtSeconds": 0.5,
    "frequencySeconds": 0.5,
    "maxRetries": 2
  },
  "beepMaxAwaitSeconds": 12
}
```
JSON ist syntaktisch valide. Felder stimmen mit Vapi-Doku überein (https://docs.vapi.ai/calls/voicemail-detection).

**Anmerkung zu `frequencySeconds: 0.5`:** Die Vapi-Doku nennt ein Minimum von 2,5 Sekunden für `frequencySeconds`. Der gesetzte Wert von 0.5 liegt unterhalb dieses Minimums — dies kann zu API-Fehler oder stillschweigender Ignorierung des Wertes führen. Empfehlung: auf `2.5` erhöhen.

### runbook.md — PROBLEM GEFUNDEN ❌
In `runbook.md`, Abschnitt "Problem: AMD erkennt Mensch als Voicemail" (ca. Zeile 384-390), ist folgender Troubleshooting-Befehl enthalten:

```bash
curl -X PATCH "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  ... \
  -d '{"transport": {"answeringMachineDetectionTimeout": 6000}}'
# Timeout: 4000ms (Standard) -> 6000ms (mehr Zeit, aber erste Sekunden Stille)
```

Dieser Befehl verwendet das seit April 2025 deprecated `transport`-Objekt. Im Kontext eines Runbooks, das als Betriebshandbuch genutzt wird, stellt dies ein operatives Risiko dar: Techniker, die dem Troubleshooting folgen, wenden veraltete Konfiguration an.

**Korrekte Lösung für diesen Troubleshooting-Fall wäre:**
```bash
curl -X PATCH "https://api.vapi.ai/assistant/$VAPI_ASSISTANT_ID" \
  ... \
  -d '{"voicemailDetection": {"provider": "vapi", "backoffPlan": {"startAtSeconds": 1.0, "frequencySeconds": 2.5, "maxRetries": 3}, "beepMaxAwaitSeconds": 20}}'
```

---

## K4 — CVE-Warnung: BESTANDEN ✅

**Geprüfte Dateien:** `setup-guide-variante-a-sipgate.md`, `setup-guide-variante-b-telnyx.md`, `runbook.md`

- `setup-guide-variante-a-sipgate.md` Zeilen 16-20: CVE-2026-29606 (CVSS 6.5 MEDIUM) dokumentiert, OpenClaw >= 2026.2.14 als Voraussetzung, Upgrade-Befehl (`npm install -g openclaw@latest`), Prüfbefehl (`openclaw --version`) und Hinweis auf `allowNgrokFreeTierLoopbackBypass` — vollständig.
- `setup-guide-variante-b-telnyx.md` Zeilen 32-36: Identischer Hinweis — vollständig.
- `runbook.md` Zeilen 5-9: CVE-Warnung im Abschnitt "Voraussetzungen" — vollständig.

---

## Verbleibende Probleme

### KRITISCH (blockiert Freigabe):
Keine kritischen Blocker.

### MITTEL (sollte vor Produktion behoben werden):

**M1 — Runbook: deprecated `transport` im Troubleshooting-Befehl**
- Datei: `runbook.md`, Abschnitt "Problem: AMD erkennt Mensch als Voicemail"
- Problem: `curl ... -d '{"transport": {"answeringMachineDetectionTimeout": 6000}}'`
- Beheben: Transport-Block durch `voicemailDetection`-Patch ersetzen (siehe K3-Abschnitt oben)

**M2 — config.json: `frequencySeconds` unterhalb Minimum**
- Datei: `configs/vapi-agent-config.json`
- Problem: `"frequencySeconds": 0.5` — Vapi-Doku gibt Minimum von 2.5 Sekunden an
- Beheben: Wert auf `2.5` setzen

---

## Gesamt-Empfehlung

**STILL NEEDS REVISION** — 2 mittlere Punkte zu beheben:

1. `runbook.md`: Deprecated `transport`-Objekt im AMD-Troubleshooting-Abschnitt durch korrekte `voicemailDetection`-PATCH-Syntax ersetzen.
2. `configs/vapi-agent-config.json`: `frequencySeconds` von `0.5` auf `2.5` erhöhen (Vapi-Minimum).

Nach Behebung dieser zwei Punkte: **APPROVED — bereit für 1-Click-Script-Erstellung.**

Die drei kritischen Fixes aus Report 1 (K1, K2, K4) sind vollständig und korrekt umgesetzt. Der Hauptblocker in K3 ist auf den config.json-Teil behoben — lediglich ein Überbleibsel im Runbook und ein Grenzwertproblem im Backoff-Plan verbleiben.
