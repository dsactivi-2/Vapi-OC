# Vapi + OpenClaw — Autonomes AI-Callcenter (Step2Job GmbH)

## Was dieser Stack macht

Dieses Blueprint beschreibt ein vollautomatisches, KI-gesteuertes Outbound-Callcenter fuer Step2Job GmbH. Das System:

- Ruf Leads automatisch an (Outbound Campaigns via CSV)
- Fuehrt qualifizierte Gespraeche auf Deutsch und Bosnisch/Serbisch
- Verwendet **OpenClaw** als lokalen LLM-Router (Port 18789, OpenAI-kompatibel) mit "Ava" (claude-sonnet-4-6) als Hauptagenten
- Erkennt Voicemail/Anrufbeantworter via AMD (Answering Machine Detection) und handelt entsprechend
- Protokolliert alle Gespraeche, transkribiert sie und speichert strukturierte Outcomes
- Skaliert von 1 auf mehrere parallele Leitungen ohne Code-Aenderung

## Variante A vs. B Vergleich

| Kriterium | Variante A — Sipgate BYO SIP | Variante B — Telnyx |
|-----------|-------------------------------|---------------------|
| **SIP Provider** | Sipgate (bestehend) | Telnyx |
| **Onboarding** | Sofort (Account vorhanden) | 1-3 Tage (KYC) |
| **Kosten/Min Outbound DE** | ~0.006 EUR/min (Sipgate Team) | ~0.004 USD/min (~0.0037 EUR) |
| **Kosten/Min Inbound** | ~0.004 EUR/min | ~0.002 USD/min (~0.0018 EUR) |
| **DID-Nummern (DE)** | Im Account enthalten | ~1.00 USD/Monat/Nummer |
| **SIP-Trunk-Einrichtung** | BYO SIP in Vapi — einfach | Elastic SIP Trunking — einfach |
| **Failover/Redundanz** | Sipgate-intern | Telnyx Multi-Region aktiv |
| **Qualitaet** | Gut (DE-Netz) | Sehr gut (Tier-1 Carrier) |
| **Support** | DE-Support, Buero Std | 24/7 Support, SLA |
| **Compliance** | DSGVO konform, DE-Server | DSGVO konform, EU-Region |
| **AMD-Unterstuetzung** | Via Vapi | Via Vapi + Telnyx nativ |
| **CNAM/Caller ID** | Sipgate Nummern | Eigene CNAM buchbar |
| **Vapi BYO SIP** | Ja (direkte Option) | Ja (Telnyx Elastic SIP) |
| **Empfehlung** | Sofortstart ohne Kosten | Langfristig guenstiger |

## Empfehlung: Wann welche Variante?

### Variante A (Sipgate) waehlen wenn:
- Sipgate-Account bereits aktiv und mit Nummern ausgestattet
- Schnellstmoeglicher Start (heute noch produktiv)
- Kein Budget fuer neuen Provider-Account (KYC, Mindestguthaben)
- Volumen unter 5.000 Minuten/Monat — Unterschied minimal

### Variante B (Telnyx) waehlen wenn:
- Skalierung auf 10.000+ Minuten/Monat geplant
- Hoechste Sprachqualitaet und Redundanz erforderlich
- 24/7 technischer Support benoetigt
- Telnyx AMD nativ in der Telefonie-Schicht gewuenscht
- Langfristig optimale Kosten (ab ~3.000 Min/Monat spart Telnyx messbar)

### Hybrid-Empfehlung fuer Step2Job:
**Start mit Variante A** (Sipgate, sofort), **Migration zu Variante B** (Telnyx) nach Validierung der Kampagnen-Logik. Der Wechsel erfordert nur eine Aenderung der SIP-Credentials in Vapi — keine Code-Aenderungen.

## Projektstruktur

```
vapi-openclaw/
├── README.md                              <- Diese Datei
├── architecture.md                        <- Diagramme und Komponentenliste
├── setup-guide-variante-a-sipgate.md     <- Vollstaendige Anleitung Sipgate
├── setup-guide-variante-b-telnyx.md      <- Vollstaendige Anleitung Telnyx
├── runbook.md                             <- Betrieb, Monitoring, Troubleshooting
├── workflows.md                           <- Detaillierte Gespraechsworkflows
├── costs.md                               <- Kostenanalyse und Break-even
└── configs/
    ├── vapi-agent-config.json            <- Vapi Agent Template
    ├── vapi-campaign.csv                 <- Beispiel Outbound-Kampagne
    ├── openclaw-provider.json            <- OpenClaw Provider Config
    └── .env.example                      <- Alle API-Keys und Variablen
```

## Schnellstart

```bash
# 1. Umgebungsvariablen konfigurieren
cp configs/.env.example .env
# .env bearbeiten mit echten Werten

# 2. Vapi Agent anlegen (aus Template)
curl -X POST https://api.vapi.ai/assistant \
  -H "Authorization: Bearer $VAPI_API_KEY" \
  -H "Content-Type: application/json" \
  -d @configs/vapi-agent-config.json

# 3. Kampagne starten
# Siehe runbook.md -> "Kampagne starten"
```

## Technologie-Stack Uebersicht

| Komponente | Technologie | Zweck |
|------------|-------------|-------|
| Voice Platform | Vapi.ai | Orchestrierung, TTS, STT, AMD |
| LLM Router | OpenClaw (Port 18789) | AI-Gespraeche, lokales Routing |
| Haupt-Agent | Ava (claude-sonnet-4-6) | Gespraeche fuehren |
| SIP Trunk A | Sipgate | Telefonie |
| SIP Trunk B | Telnyx | Telefonie (Alternative) |
| TTS Voice | ElevenLabs / Vapi native | Sprachsynthese DE+BS |
| STT | Deepgram (via Vapi) | Spracherkennung |
| Daten | CSV / Webhook | Lead-Import, Outcomes |
