# Architektur — Vapi + OpenClaw AI-Callcenter

## Variante A: Vapi + Sipgate BYO SIP

```
ASCII-STACK VARIANTE A
======================

+------------------+    CSV/API    +-------------------+
|  Step2Job CRM    |-------------->|  Campaign Manager |
|  (Lead-Quelle)   |               |  (local script)   |
+------------------+               +-------------------+
                                           |
                                    REST API Call
                                           |
                                           v
+------------------+              +-------------------+
|   Sipgate SIP    |<------------>|    Vapi.ai        |
|   Trunk (DE)     |   SIP/RTP   |   Platform        |
|   (BYO SIP)      |             |   (US Cloud)      |
+------------------+             |                   |
        ^                        |  - STT: Deepgram  |
        |                        |  - AMD Detection  |
    PSTN/VoIP                    |  - Call Recording |
        |                        |  - Webhooks       |
+------------------+             +-------------------+
|   Lead (Anruf)   |                      |
|   Telefon        |             Custom LLM Endpoint
+------------------+                      |
                                           v
                               +-------------------+
                               |   OpenClaw        |
                               |   Port 18789      |
                               |   (localhost)     |
                               |                   |
                               |  +-------------+  |
                               |  |  Ava Agent  |  |
                               |  | sonnet-4-6  |  |
                               |  +-------------+  |
                               +-------------------+
                                           |
                               Anthropic Claude API
                                           |
                               +-------------------+
                               |  claude-sonnet-4-6|
                               |  (Anthropic Cloud)|
                               +-------------------+
```

## Variante B: Vapi + Telnyx Elastic SIP

```
ASCII-STACK VARIANTE B
======================

+------------------+    CSV/API    +-------------------+
|  Step2Job CRM    |-------------->|  Campaign Manager |
|  (Lead-Quelle)   |               |  (local script)   |
+------------------+               +-------------------+
                                           |
                                    REST API Call
                                           |
                                           v
+------------------+              +-------------------+
|   Telnyx         |<------------>|    Vapi.ai        |
|   Elastic SIP    |   SIP/RTP   |   Platform        |
|   Trunk (Tier-1) |             |   (US Cloud)      |
+------------------+             |                   |
        ^                        |  - STT: Deepgram  |
        |                        |  - AMD Detection  |
    PSTN/VoIP                    |  - Call Recording |
        |                        |  - Webhooks       |
+------------------+             +-------------------+
|   Lead (Anruf)   |                      |
|   Telefon        |             Custom LLM Endpoint
+------------------+                      |
                                           v
                               +-------------------+
                               |   OpenClaw        |
                               |   Port 18789      |
                               |   (localhost)     |
                               |                   |
                               |  +-------------+  |
                               |  |  Ava Agent  |  |
                               |  | sonnet-4-6  |  |
                               |  +-------------+  |
                               +-------------------+
                                           |
                               Anthropic Claude API
                                           |
                               +-------------------+
                               |  claude-sonnet-4-6|
                               |  (Anthropic Cloud)|
                               +-------------------+
```

---

## Mermaid Diagramme

### Outbound Call Flow (Agent ruft Lead an)

```mermaid
sequenceDiagram
    participant CRM as Step2Job CRM
    participant CM as Campaign Manager
    participant VAPI as Vapi.ai
    participant SIP as SIP Trunk (Sipgate/Telnyx)
    participant LEAD as Lead Telefon
    participant OC as OpenClaw :18789
    participant AVA as Ava (claude-sonnet-4-6)

    CRM->>CM: Export Leads CSV (name, phone, job_profile)
    CM->>VAPI: POST /call/outbound {phone, assistantId, metadata}
    VAPI->>SIP: SIP INVITE (from: Step2Job Nummer)
    SIP->>LEAD: PSTN Anruf klingelt

    alt Lead nimmt ab
        LEAD->>SIP: SIP 200 OK
        SIP->>VAPI: Call verbunden (RTP stream)
        VAPI->>VAPI: AMD Check (2-4 Sekunden)
        VAPI->>OC: POST /v1/chat/completions (first message)
        OC->>AVA: Route zu Ava Agent
        AVA-->>OC: Begruessungstext (DE/BS)
        OC-->>VAPI: Antwort-Text
        VAPI->>VAPI: TTS Synthese (ElevenLabs/native)
        VAPI->>LEAD: Sprachausgabe Begruessen

        loop Gespraech
            LEAD->>VAPI: Spracheingang (RTP audio)
            VAPI->>VAPI: STT Transkription (Deepgram)
            VAPI->>OC: POST /v1/chat/completions (transkript)
            OC->>AVA: Kontext + Antwort generieren
            AVA-->>OC: Gespraechsantwort
            OC-->>VAPI: Text
            VAPI->>LEAD: TTS Sprachausgabe
        end

        VAPI->>VAPI: Gespräch beenden (Outcome: qualified/not-qualified)
        VAPI->>CM: Webhook: call.ended {outcome, transcript, duration}
        CM->>CRM: Outcome speichern + Lead updaten

    else AMD: Voicemail erkannt
        VAPI->>VAPI: AMD Voicemail bestätigt
        VAPI->>OC: AMD-Trigger: voicemail_message
        OC->>AVA: Voicemail-Text generieren
        AVA-->>OC: Kurze Nachricht (<30s)
        OC-->>VAPI: Voicemail-Text
        VAPI->>LEAD: Voicemail-Nachricht abspielen
        VAPI->>SIP: SIP BYE
        VAPI->>CM: Webhook: call.ended {outcome: voicemail}

    else Lead nimmt nicht ab
        SIP->>VAPI: No Answer / Busy / Rejected
        VAPI->>CM: Webhook: call.ended {outcome: no-answer}
        CM->>CM: Retry nach Retry-Policy planen
    end
```

### Inbound Call Flow

```mermaid
sequenceDiagram
    participant LEAD as Lead (ruft an)
    participant SIP as SIP Trunk
    participant VAPI as Vapi.ai
    participant OC as OpenClaw :18789
    participant AVA as Ava (claude-sonnet-4-6)
    participant CRM as Step2Job CRM

    LEAD->>SIP: PSTN Anruf an Step2Job Nummer
    SIP->>VAPI: SIP INVITE (inbound)
    VAPI->>VAPI: Caller-ID lookup / CRM check
    VAPI->>OC: POST /v1/chat/completions (inbound context)
    OC->>AVA: Inbound-System-Prompt + Caller-ID
    AVA-->>OC: Begruessungstext (personalisiert falls bekannt)
    OC-->>VAPI: Begruessungstext
    VAPI->>VAPI: TTS Synthese
    VAPI->>LEAD: "Guten Tag, hier ist Ava von Step2Job..."

    loop Gespraech
        LEAD->>VAPI: Spracheingang
        VAPI->>VAPI: STT (Deepgram, DE/BS autodetect)
        VAPI->>OC: Chat Completion Request
        OC->>AVA: Antwort mit CRM-Kontext
        AVA-->>OC: Antwort / Tool-Call (z.B. Termin buchen)

        alt Tool-Call: Termin buchen
            OC->>CRM: POST /appointments {lead_id, time}
            CRM-->>OC: Bestätigung
            OC->>AVA: Termin bestaetigt
            AVA-->>OC: Bestaetigungstext
        end

        OC-->>VAPI: Text
        VAPI->>LEAD: TTS Sprachausgabe
    end

    VAPI->>VAPI: Gespraech beendet
    VAPI->>CRM: Webhook: call.ended {transcript, outcome, duration}
    CRM->>CRM: Lead-Status aktualisieren
```

### AMD / Voicemail Detection Flow

```mermaid
sequenceDiagram
    participant VAPI as Vapi.ai
    participant AMD as AMD Engine (Vapi intern)
    participant SIP as SIP Trunk
    participant LEAD as Lead Telefon
    participant OC as OpenClaw
    participant CM as Campaign Manager

    VAPI->>SIP: SIP INVITE (outbound)
    SIP->>LEAD: Anruf klingelt
    LEAD->>SIP: SIP 200 OK (verbunden)
    SIP->>VAPI: Call verbunden

    VAPI->>AMD: Audio-Stream aktivieren
    Note over AMD: Analysiert erste 2-4 Sekunden Audio
    Note over AMD: Kriterien: Stille, Ton-Muster, Greeting-Laenge

    alt AMD Ergebnis: Human (Mensch erkannt)
        AMD->>VAPI: detection: human (confidence: high)
        VAPI->>OC: Chat-Start mit human-Context
        OC->>VAPI: Begruessungstext
        VAPI->>LEAD: "Guten Tag, mein Name ist Ava..."
        Note over VAPI,LEAD: Normaler Gespraechsverlauf

    else AMD Ergebnis: Machine (Voicemail)
        AMD->>VAPI: detection: machine (confidence: high)
        VAPI->>VAPI: machineDetectionAction: hangupOnMachine ODER leaveMessage

        alt Action: leaveMessage
            VAPI->>OC: POST /v1/chat/completions {trigger: voicemail, lead_context}
            OC->>VAPI: Voicemail-Script (<25 Sekunden)
            VAPI->>LEAD: Voicemail abspielen
            VAPI->>SIP: SIP BYE nach Nachricht
        else Action: hangupOnMachine
            VAPI->>SIP: SIP BYE sofort
        end

        VAPI->>CM: Webhook {outcome: voicemail, callId, leadPhone}
        CM->>CM: Lead markieren: voicemail_left=true, retry_after=24h

    else AMD Ergebnis: Unknown / Timeout
        AMD->>VAPI: detection: unknown
        VAPI->>OC: Chat-Start mit uncertain-Context
        OC->>VAPI: Vorsichtige Begruessen (kurz, hoert auf Reaktion)
        Note over VAPI,LEAD: Anhand erster Reaktion entscheiden
    end

    VAPI->>CM: Webhook: call.ended {amdResult, outcome, duration}
```

---

## Komponentenliste

### Variante A

| Komponente | Name/Version | Port/Endpoint | Rolle |
|------------|-------------|---------------|-------|
| Voice Platform | Vapi.ai (aktuelle API v1) | api.vapi.ai | Orchestrierung aller Anrufe |
| LLM Router | OpenClaw (lokal) | localhost:18789 | AI-Router, OpenAI-kompatibel |
| Haupt-Agent | Ava (claude-sonnet-4-6) | via OpenClaw | Gespraeche fuehren |
| LLM Backend | Anthropic Claude API | api.anthropic.com | Sprachmodell |
| SIP Trunk | Sipgate Team | SIP: 212.9.44.242:5060 | Telefonie DE |
| STT | Deepgram Nova-2 | via Vapi (embedded) | Spracherkennung DE/BS |
| TTS | ElevenLabs / Vapi native | via Vapi | Sprachsynthese |
| AMD | Vapi AMD Engine | via Vapi (embedded) | Anrufbeantwortererkennung |
| Campaign Script | Python 3.x (lokal) | localhost | CSV -> Vapi API |
| Webhook Receiver | FastAPI / ngrok (lokal) | localhost:8080 | Vapi Webhooks empfangen |

### Variante B

| Komponente | Name/Version | Port/Endpoint | Rolle |
|------------|-------------|---------------|-------|
| Voice Platform | Vapi.ai (aktuelle API v1) | api.vapi.ai | Orchestrierung aller Anrufe |
| LLM Router | OpenClaw (lokal) | localhost:18789 | AI-Router, OpenAI-kompatibel |
| Haupt-Agent | Ava (claude-sonnet-4-6) | via OpenClaw | Gespraeche fuehren |
| LLM Backend | Anthropic Claude API | api.anthropic.com | Sprachmodell |
| SIP Trunk | Telnyx Elastic SIP | SIP: sip.telnyx.com:5060 | Telefonie Tier-1 |
| STT | Deepgram Nova-2 | via Vapi (embedded) | Spracherkennung DE/BS |
| TTS | ElevenLabs / Vapi native | via Vapi | Sprachsynthese |
| AMD | Vapi AMD Engine | via Vapi (embedded) | Anrufbeantwortererkennung |
| Campaign Script | Python 3.x (lokal) | localhost | CSV -> Vapi API |
| Webhook Receiver | FastAPI / ngrok (lokal) | localhost:8080 | Vapi Webhooks empfangen |

---

## Datenfluss: Von Kampagnen-CSV bis Gespraechsende

```
PHASE 1: VORBEREITUNG
---------------------
campaigns/leads.csv
  |
  | [Felder: name, phone, job_profile, language, priority]
  v
campaign_launcher.py
  |
  | Validierung (Telefonnummern E.164, Duplikat-Check)
  v
Bereinigte Lead-Liste im Speicher

PHASE 2: ANRUF-INITIIERUNG
--------------------------
campaign_launcher.py
  |
  | POST https://api.vapi.ai/call
  | {assistantId, customer.number, metadata: {lead_name, job_profile, language}}
  v
Vapi.ai erstellt Call-Objekt (callId zugewiesen)
  |
  | Vapi -> SIP Trunk -> PSTN
  v
Telefon des Leads klingelt

PHASE 3: VERBINDUNGSAUFBAU
--------------------------
Lead nimmt ab
  |
  | Vapi AMD: 2-4s Audio-Analyse
  v
AMD-Ergebnis: human / machine / unknown
  |
  | [human] --> Gespraeche starten
  | [machine] --> Voicemail-Flow
  v
Vapi sendet erste System-Message an OpenClaw

PHASE 4: AI-GESPRAECH
---------------------
Vapi -> POST http://localhost:18789/v1/chat/completions
  |
  | {model: "openclaw/ava", messages: [system, history...], stream: true}
  v
OpenClaw routet zu Ava (claude-sonnet-4-6)
  |
  | Claude generiert Antwort (streaming)
  v
OpenClaw -> Vapi (SSE stream)
  |
  | Vapi TTS: Text -> Audio (ElevenLabs)
  v
Audio -> Lead

PHASE 5: TRANSKRIPTION & OUTCOME
---------------------------------
Gespraech endet (Lead legt auf / Ava beendet)
  |
  | Vapi sendet Webhook an localhost:8080
  | {event: call.ended, callId, transcript, duration, endedReason}
  v
webhook_receiver.py
  |
  | Parst Outcome aus Transkript (qualified/not-qualified/callback/voicemail)
  v
Ergebnis speichern:
  ├── outcomes/2026-03-24.jsonl  (alle Outcomes des Tages)
  ├── callbacks/pending.csv      (Rueckruf-Leads)
  └── CRM Update (optional via API)

PHASE 6: RETRY-LOGIK
--------------------
Campaign Manager prueft nach jeder Batch-Runde:
  |
  | no-answer -> Retry nach 2h (max 3x)
  | voicemail -> Retry nach 24h (max 1x)
  | busy -> Retry nach 30min (max 2x)
  | qualified/not-qualified -> kein Retry
  v
Neue Anrufe fuer faellige Retries
```
