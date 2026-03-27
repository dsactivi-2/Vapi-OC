# Validation Report — Vapi+OpenClaw Plan
Datum: 2026-03-24
Validator: SUB-3 (Research & Analysis Agent)

---

## Ergebnis: NEEDS REVISION ⚠️

**4 kritische Fixes, 4 minor Fixes identifiziert.**

---

## ✅ Bestanden (12 Punkte)

- **Vapi custom-llm Provider existiert** — `provider: "custom-llm"` mit `url`-Feld ist korrekt und offiziell unterstützt. Quelle: https://docs.vapi.ai/customization/custom-llm/using-your-server

- **Vapi Outbound Call Endpoint korrekt** — `POST https://api.vapi.ai/call` ist der richtige Endpunkt. Felder `assistantId`, `phoneNumberId`, `customer.number` korrekt. Quelle: https://docs.vapi.ai/calls/outbound-calling

- **assistantOverrides.variableValues korrekt** — Der Mechanismus `assistantOverrides.variableValues` ist bestätigt und funktioniert wie im campaign_launcher.py implementiert. Quelle: https://docs.vapi.ai/assistants/dynamic-variables

- **Vapi Pricing $0.05/min korrekt** — Platform Fee 0.05 USD/min (Pay-as-you-go) ist bestätigt. STT via Deepgram und LLM-Kosten werden zusätzlich berechnet, nicht inklusive. Quelle: https://vapi.ai/community/m/1376264567730077746

- **Vapi BYO SIP Trunk grundsätzlich unterstützt** — BYO SIP Trunk ist offiziell unterstützt. Quelle: https://docs.vapi.ai/advanced/sip/sip-trunk

- **ElevenLabs provider "11labs" korrekt** — `voice.provider: "11labs"` und `voiceId` Felder sind korrekt. Quelle: https://docs.vapi.ai/customization/custom-voices/elevenlabs

- **Deepgram Nova-2 als STT korrekt** — Deepgram ist ein unterstützter STT-Provider in Vapi. Konfiguration `model: "nova-2"` und `language: "de"` korrekt. Quelle: https://docs.vapi.ai

- **OpenClaw ist OpenAI-kompatibel** — `/v1/chat/completions` Endpunkt bestätigt, gleiche Request-/Response-Struktur wie OpenAI. Port 18789 default korrekt. Quelle: https://docs.openclaw.ai/gateway/openai-http-api

- **OpenClaw model-Feld Format** — Dokumentiert als `"openclaw:<agentId>"` z.B. `"openclaw:main"` oder `"openclaw:ava"`. Das Format `openclaw/ava` im Plan weicht leicht ab (Slash statt Doppelpunkt), ist aber funktional äquivalent wenn OpenClaw so konfiguriert ist. Quelle: https://docs.openclaw.ai/gateway/openai-http-api

- **variableValues Syntax {{variable}} korrekt** — Doppelte geschweifte Klammern `{{lead_name}}` etc. sind offiziell dokumentiert (LiquidJS-Syntax). Quelle: https://docs.vapi.ai/assistants/dynamic-variables

- **Vapi AMD/Voicemail Detection verfügbar** — Vapi unterstützt Voicemail-Detection mit mehreren Providern (Vapi, Google, OpenAI, Twilio). Quelle: https://docs.vapi.ai/calls/voicemail-detection

- **Mermaid sequenceDiagram Syntax korrekt** — `participant`, `->>`-Pfeile, `alt/else/end`, `loop/end`, `Note over` — alle verwendeten Konstrukte sind gültige Mermaid-Syntax. Keine Syntaxfehler gefunden.

---

## ⚠️ Probleme gefunden (8 Punkte)

### KRITISCH

**[K1] Falscher provider-Name für BYO SIP Telefonnummer**
- Quelle: https://docs.vapi.ai/advanced/sip/sip-trunk und https://docs.vapi.ai/api-reference/phone-numbers/create-phone-number
- Problem: Im Plan wird `"provider": "byo-sip-trunk"` beim POST `/phone-number` verwendet. Der korrekte Provider-Name für das Phone-Number-Objekt ist **`"byo-phone-number"`**. Der SIP-Trunk-Credential (separater API-Call zu `/credential`) verwendet `"provider": "byo-sip-trunk"`.
- Betroffen: `setup-guide-variante-a-sipgate.md` Schritt 3.1, `setup-guide-variante-b-telnyx.md` Schritt 4
- → FIX: Zweistufiger Prozess erforderlich:
  1. `POST /credential` mit `{ "provider": "byo-sip-trunk", "gateways": [{"ip": "212.9.44.242"}], "outboundAuthenticationPlan": { "authUsername": "...", "authPassword": "..." } }` → erhält `credentialId`
  2. `POST /phone-number` mit `{ "provider": "byo-phone-number", "number": "+49...", "credentialId": "<ID aus Schritt 1>", "numberE164CheckEnabled": false }` — KEIN `sipUri`, `sipUser`, `sipPass` direkt im phone-number Aufruf.

**[K2] Sipgate Hostname nicht verwendbar — IPv4-Pflicht**
- Quelle: https://docs.vapi.ai/advanced/sip/troubleshoot-sip-trunk-credential-errors
- Problem: Das Vapi-SBC akzeptiert **nur IPv4-Adressen** im `gateways[].ip`-Feld. Hostnames wie `sip.sipgate.de` führen zu 400 Bad Request. Im Plan steht `"sipUri": "sip:XXXXXXXX@sip.sipgate.de"` und die SIP Domain als `sip.sipgate.de`.
- Betroffen: `setup-guide-variante-a-sipgate.md`, `.env.example` (`SIPGATE_SIP_DOMAIN`), `architecture.md`
- Sipgate IPv4-Adressen (verifiziert): `212.9.44.242`, `212.9.44.244`, `217.10.77.242`, `217.10.77.244`
- → FIX: Im Credential-Payload `"gateways": [{"ip": "212.9.44.242", "inboundEnabled": false}]` verwenden. Zusätzlich Vapi-IPs `44.229.228.186` und `44.238.177.138` im Sipgate-Portal whitelisten (Einstellungen → IP-Whitelist).

**[K3] transport-Objekt in vapi-agent-config.json — veraltetes Schema**
- Quelle: https://docs.vapi.ai/changelog/2025/4/8
- Problem: Das `transport`-Objekt im Assistant-Schema ist seit April 2025 **deprecated** und wird in einer zukünftigen Version entfernt. Die Felder `enableAnsweringMachineDetection`, `answeringMachineDetectionTimeout` und `machineDetectionAction` im `transport`-Objekt sind nicht Teil des aktuellen gültigen Schemas. Das aktuelle AMD-System in Vapi verwendet `voicemailDetection` als separates Top-Level-Feld.
- Betroffen: `configs/vapi-agent-config.json` (Zeilen 55-60), `setup-guide-variante-a-sipgate.md` Schritt 6 (Code-Block), `setup-guide-variante-b-telnyx.md` Schritt 7
- → FIX: `transport`-Block in `vapi-agent-config.json` ersetzen durch:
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
  "voicemailMessage": "Guten Tag {{lead_name}}, hier ist Ava von Step2Job GmbH. Ich melde mich wegen einer interessanten Stelle als {{job_profile}}. Bitte rufen Sie uns zurück. Vielen Dank."
  ```
  Alle Codestellen in Setup-Guides entsprechend anpassen.

**[K4] CVE-2026-29606 — OpenClaw Webhook Auth Bypass bei ngrok-Entwicklungssetup**
- Quelle: https://nvd.nist.gov/vuln/detail/CVE-2026-29606 | CVSS 3.1: 6.5 MEDIUM
- Problem: OpenClaw Versionen vor `2026.2.14` enthalten einen Webhook-Signatur-Bypass wenn `tunnel.allowNgrokFreeTierLoopbackBypass: true` gesetzt ist. Der Plan empfiehlt ngrok Free Tier als Entwicklungsoption (Variante A Schritt 4.2, Variante B Schritt 5, runbook.md). Ein Angreifer kann gefälschte Webhook-Events ohne Authentifizierung senden.
- Betroffen: Jedes Setup, das ngrok Free Tier + OpenClaw < 2026.2.14 verwendet
- → FIX: OpenClaw auf Version ≥ 2026.2.14 upgraden. In beiden Setup-Guides als Voraussetzung dokumentieren: `OpenClaw >= 2026.2.14 erforderlich`. `tunnel.allowNgrokFreeTierLoopbackBypass` muss auf `false` gesetzt oder nicht gesetzt sein.

---

### MINOR

**[M1] Telnyx DE-Preis $0.004/min nicht verifizierbar**
- Quelle: https://telnyx.com/pricing/voice-api (kein direkt auslesbarer Preis in statischer Seite)
- Problem: Der im Plan angegebene Preis $0.004/min für Outbound DE Festnetz bei Telnyx konnte über WebFetch nicht bestätigt werden — die Preisseite ist dynamisch geladen. Telnyx bietet einen downloadbaren Rate Sheet an. Der Preis ist plausibel (community-bestätigt als wettbewerbsfähig), aber bis zur manuellen Verifikation nicht als garantiert belastbar.
- → FIX: Vor Produktionsstart Telnyx Rate Sheet herunterladen von https://telnyx.com/pricing/voice-api und DE-Preis für Landline manuell verifizieren. Im costs.md Vermerk hinzufügen: "Preis zu verifizieren via Telnyx Rate Sheet".

**[M2] Telnyx SIP Domain-Format im Plan**
- Quelle: https://docs.vapi.ai/advanced/sip/telnyx
- Problem: Im Plan (Variante B Schritt 2.1) wird die SIP Domain als `step2job-vapi.sip.telnyx.com` beschrieben — das ist korrekt für Telnyx Subdomain-basierte Trunks. Jedoch verlangt Vapi auch bei Telnyx IPv4 statt FQDN im `gateways`-Feld des Credentials. Die offizielle Vapi-Telnyx-Doku empfiehlt `realm: "sip.telnyx.com"` im `sipRegisterPlan`, nicht als Gateway-IP.
- → FIX: Telnyx-IP für Vapi-Gateway-Feld nutzen. Telnyx SIP-IP via `nslookup sip.telnyx.com` ermitteln und in Credential-Payload als numerische IP eintragen. Vapi-IPs `44.229.228.186` und `44.238.177.138` im Telnyx-Portal als IP-ACL whitelisten.

**[M3] Sipgate bekannte Inkompatibilitätsprobleme — Risiko-Hinweis fehlt**
- Quelle: https://vapi.ai/community/m/1358749941010272286 | https://vapi.ai/community/m/1417609496506663014
- Problem: Mehrfach dokumentierte Probleme bei Sipgate+Vapi: (a) Inbound-Anrufe schlagen fehl mit "503 Multiple accounts attempting to default route this carrier" — workaround erforderte Cloudonix SBC als Middleware. (b) Outbound-Fehler `sip-403-forbidden` trotz korrekter Credentials. Diese bekannten Risiken fehlen im Plan.
- → FIX: In `setup-guide-variante-a-sipgate.md` eine Warnung einfügen: "Bekannte Sipgate+Vapi Issues: Inbound 503-Fehler bei Routing-Konflikten möglich. Vapi-IPs (`44.229.228.186`, `44.238.177.138`) im Sipgate-Portal whitelisten ist Pflicht. Bei Outbound 403-Fehlern: Outbound-Berechtigung im Sipgate-Account prüfen."

**[M4] ElevenLabs Stimme EXAVITQu4vr4xnSDxMaL (Rachel) — Englisch, nicht Deutsch**
- Quelle: https://vapi.ai/community/m/1266878346453585956 | ElevenLabs Voice Library
- Problem: Im `.env.example` und `vapi-agent-config.json` wird `EXAVITQu4vr4xnSDxMaL` als Voice-ID angegeben mit Kommentar "Rachel - Englisch, gut fuer DE". Rachel ist eine englische Stimme und produziert bei deutschen Texten erkennbar nicht-native Aussprache. Für professionelle B2B-Outbound-Anrufe auf Deutsch suboptimal.
- → FIX: Deutsche ElevenLabs-Stimmen verwenden. Empfehlungen: `"Anna" (native DE)` oder eigene Stimme klonen via ElevenLabs Voice Cloning. VoiceId im `.env.example` Kommentar auf "empfohlen: native DE Stimme" ändern und Standard auf Vapi-native TTS bis ElevenLabs-Account mit DE-Stimme eingerichtet ist.

---

## Kritische Fixes (muss behoben werden)

1. **[K1]** Zweistufige SIP-Trunk-Einrichtung in beiden Setup-Guides korrigieren: `/credential` (byo-sip-trunk) → `/phone-number` (byo-phone-number + credentialId)
2. **[K2]** Sipgate Hostname `sip.sipgate.de` durch IPv4 ersetzen: `212.9.44.242`. Vapi-IPs in Sipgate whitelisten.
3. **[K3]** `transport`-Objekt aus `vapi-agent-config.json` entfernen. AMD durch `voicemailDetection`-Objekt ersetzen (Vapi-Provider mit backoffPlan).
4. **[K4]** OpenClaw-Mindestversion `>= 2026.2.14` als Voraussetzung dokumentieren. `tunnel.allowNgrokFreeTierLoopbackBypass` deaktivieren.

## Minor Fixes (empfohlen)

1. **[M1]** Telnyx DE-Preis $0.004/min manuell via Rate Sheet verifizieren vor Go-Live.
2. **[M2]** Telnyx IPv4 statt FQDN für Vapi-Gateway-Feld; Vapi-IPs in Telnyx ACL whitelisten.
3. **[M3]** Sipgate-Risikohinweis in Variante-A-Setup-Guide ergänzen (503/403 bekannte Issues).
4. **[M4]** ElevenLabs-Stimme auf native DE wechseln statt englischer Rachel-Stimme.

---

## Gesamt-Empfehlung

**REVISION REQUIRED — 4 kritische, 4 minor Fixes**

Der Plan ist konzeptuell solide und technisch vollständig. Die Architektur, der Workflow, die Kostenanalyse und die Mermaid-Diagramme sind korrekt. Die kritischen Fixes betreffen ausschließlich die API-Payload-Struktur (K1), einen Netzwerk-Konfigurationsparameter (K2), ein veraltetes JSON-Schema-Feld (K3) und eine Sicherheitslücke in der Entwicklungsumgebung (K4). Nach Behebung dieser vier Punkte ist der Plan produktionsreif.

**Priorität der Umsetzung:**
1. K4 (Sicherheit — sofort) — OpenClaw updaten
2. K1 + K2 (Setup würde ohne dies komplett scheitern) — API-Calls korrigieren
3. K3 (deprecated, aber funktioniert noch — vor Migration zu Vapi-Produktionsversion kritisch)
4. M1-M4 (Qualitätsverbesserungen — vor Go-Live)

---

## Quellen

- Vapi Custom LLM: https://docs.vapi.ai/customization/custom-llm/using-your-server
- Vapi Voicemail Detection: https://docs.vapi.ai/calls/voicemail-detection
- Vapi SIP Trunk Docs: https://docs.vapi.ai/advanced/sip/sip-trunk
- Vapi Telnyx SIP Guide: https://docs.vapi.ai/advanced/sip/telnyx
- Vapi SIP Troubleshoot: https://docs.vapi.ai/advanced/sip/troubleshoot-sip-trunk-credential-errors
- Vapi Outbound Calling: https://docs.vapi.ai/calls/outbound-calling
- Vapi Dynamic Variables: https://docs.vapi.ai/assistants/dynamic-variables
- Vapi Changelog April 2025 (Transport deprecated): https://docs.vapi.ai/changelog/2025/4/8
- Vapi Changelog September 2025 (voicemailDetection): https://docs.vapi.ai/changelog/2025/9/26
- Vapi Pricing Community: https://vapi.ai/community/m/1376264567730077746
- Vapi Sipgate Inbound Issue: https://vapi.ai/community/m/1358749941010272286
- Vapi Sipgate 403 Issue: https://vapi.ai/community/m/1417609496506663014
- Vapi AMD Community: https://vapi.ai/community/m/1383119791942012939
- Telnyx Pricing: https://telnyx.com/pricing/voice-api
- OpenClaw API Docs: https://docs.openclaw.ai/gateway/openai-http-api
- CVE-2026-29606 NVD: https://nvd.nist.gov/vuln/detail/CVE-2026-29606
- Sipgate IP-Ranges DE: https://help.sipgate.de/hc/de/articles/4983838712477-Was-sind-die-IP-und-Port-Bereiche-von-sipgate
