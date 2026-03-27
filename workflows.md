# Workflows — Detaillierte Gespraeche und Logik

## 1. Lead-Qualifying-Workflow

### Gespraeche-Phasen

```
PHASE 1: BEGRUESSEN (0-30 Sekunden)
-------------------------------------
Ava: "Guten Tag, mein Name ist Ava, ich rufe im Auftrag von Step2Job GmbH an.
      Spreche ich mit [Lead-Name]?"

Wenn JA:
  -> PHASE 2

Wenn NEIN / Falsche Person:
  Ava: "Entschuldigung, koennten Sie mir sagen, wann ich [Lead-Name] erreichen kann?"
  Bei Antwort: Callback-Zeit notieren, Gespraech beenden
  Bei keiner Antwort: Hoeflich beenden, Outcome: wrong-person

Wenn "Wer ist das? / Woher haben Sie meine Nummer?":
  Ava: "Ich bin Ava von Step2Job GmbH, einer Personalvermittlung. Wir helfen
        Fachkraefte in der Region bei der Jobsuche. Ihre Kontaktdaten wurden uns
        uebermittelt. Haben Sie einen Moment Zeit?"
```

```
PHASE 2: EINVERSTAENDNIS-CHECK (15 Sekunden)
--------------------------------------------
Ava: "Haben Sie gerade kurz 2-3 Minuten Zeit? Ich habe eine interessante
      Stellenmoeglichkeit als [Job-Profil] fuer Sie."

Wenn JA: -> PHASE 3
Wenn NEIN / Beschaeftigt:
  Ava: "Natuerlich, kein Problem. Wann waere ein besserer Zeitpunkt fuer Sie?"
  Bei Zeitangabe: Callback planen, Outcome: callback
  Bei "Kein Interesse": -> PHASE ABLEHNUNG
```

```
PHASE 3: STELLEN-PRAESENTATION (60 Sekunden)
--------------------------------------------
Ava: "Wir suchen aktuell einen [Job-Profil] fuer einen unserer Kunden
      in der Region. Die Stelle bietet:
      - Unbefristeten Vertrag nach der Probezeit
      - Faire Verguetung nach Tarif
      - Gute Entwicklungsmoeglichkeiten

      Klingt das grundsaetzlich interessant fuer Sie?"

Wenn JA: -> PHASE 4
Wenn NEIN + Begruendung: Begruendung protokollieren, Outcome: not-qualified
Wenn NEIN ohne Begruendung: 1x nachfragen, dann Outcome: not-qualified
```

```
PHASE 4: QUALIFIZIERUNGSFRAGEN (90 Sekunden)
--------------------------------------------
Ava fragt in dieser Reihenfolge:

Q1: "Haben Sie bereits Erfahrung als [Job-Profil]?"
    -> Antwort in structured_data.experience notieren

Q2: "Wann koennte ein Einstieg fuer Sie in Frage kommen?"
    -> Antwort in structured_data.start_availability notieren

Q3: "Was sind Ihre Gehaltsvorstellungen?"
    -> Antwort in structured_data.salary_expectation notieren

OPTIONAL Q4 (nur wenn Q1-Q3 positiv):
    "Haben Sie einen gueltigen Fuehrerschein?" (relevant fuer Logistik-Stellen)

Wenn alle Q positiv: -> PHASE 5 (TERMINVEREINBARUNG)
Wenn K.O.-Kriterium (z.B. kein Fuehrerschein benoetigt): -> PHASE ABLEHNUNG
```

```
PHASE 5: TERMINVEREINBARUNG (45 Sekunden)
-----------------------------------------
Ava: "Super, das klingt sehr gut. Darf ich einen Termin fuer ein
      ausfuehrlicheres Gespraech mit unserem Team vereinbaren?
      Wann passt es Ihnen: Morgen oder uebermorgen?"

Bei Terminangabe:
  Ava: "Perfekt, ich notiere [Datum/Zeit]. Sie erhalten kurz darauf eine
        Bestaetigung per SMS. Haben Sie noch Fragen?"
  Outcome: qualified + appointment_scheduled

Bei "Ich melde mich selbst":
  Ava: "Natuerlich. Unsere Nummer ist die auf Ihrem Display. Darf ich Ihnen
        trotzdem ein kurzes Informations-SMS senden?"
  Outcome: qualified + callback_requested
```

```
PHASE ABLEHNUNG (15-30 Sekunden)
---------------------------------
Ava: "Ich verstehe das vollkommen. Darf ich Sie fragen, was der Hauptgrund
      fuer Ihr Desinteresse ist? Damit koennen wir in Zukunft besser auf
      Ihre Beduerfnisse eingehen."

Nach Antwort (oder bei erneutem NEIN):
  Ava: "Vielen Dank fuer Ihre Ehrlichkeit. Sollte sich etwas aendern,
        stehen wir Ihnen gerne zur Verfuegung. Einen schoenen Tag noch."
  Outcome: not-qualified + reason protokolliert
```

---

## 2. Callback-Workflow

### Trigger-Bedingungen fuer Callback

Ein Callback wird eingeplant bei:
- Lead nicht erreichbar (no-answer, busy)
- Lead bittet um Rueckruf zu bestimmter Zeit
- AMD: Voicemail hinterlassen
- Lead muss noch nachdenken (soft-no / indecisive)

### Callback-Planung

```python
# callback_scheduler.py — Verarbeitet Callbacks aus Outcomes
import json
import csv
from datetime import datetime, timedelta

def process_callbacks(outcomes_file: str) -> list:
    """Liest Outcomes und erstellt Callback-Liste."""
    callbacks = []

    with open(outcomes_file) as f:
        for line in f:
            outcome = json.loads(line)
            reason = outcome.get("ended_reason", "")

            if reason == "customer-did-not-answer":
                # Retry nach 2h
                callback_time = datetime.utcnow() + timedelta(hours=2)
                callbacks.append({
                    "call_id": outcome["call_id"],
                    "reason": "no-answer",
                    "callback_time": callback_time.isoformat(),
                    "retry_count": outcome.get("retry_count", 0) + 1
                })

            elif reason == "voicemail":
                # Retry nach 24h
                callback_time = datetime.utcnow() + timedelta(hours=24)
                callbacks.append({
                    "call_id": outcome["call_id"],
                    "reason": "voicemail",
                    "callback_time": callback_time.isoformat(),
                    "retry_count": 1
                })

            elif "callback_time" in outcome.get("analysis", {}).get("structuredData", {}):
                # Lead hat spezifische Zeit genannt
                requested_time = outcome["analysis"]["structuredData"]["callback_time"]
                callbacks.append({
                    "call_id": outcome["call_id"],
                    "reason": "requested",
                    "callback_time": requested_time,
                    "retry_count": 0
                })

    return callbacks

# Ausgabe als neue Kampagnen-CSV
callbacks = process_callbacks("outcomes/2026-03-24.jsonl")
print(f"{len(callbacks)} Callbacks geplant")
```

### Callback-Prompt fuer Ava

Bei Callback-Anrufen erhält Ava einen angepassten Kontext:

```
System-Prompt Ergaenzung fuer Callback:
"WICHTIG: Dies ist ein Rueckruf. Der Kandidat {{lead_name}} war beim ersten Anruf
nicht erreichbar. Beziehe dich hoeflich darauf:
'Guten Tag {{lead_name}}, ich rufe noch einmal von Step2Job GmbH an.
Wir hatten vorhin versucht, Sie zu erreichen...'

Falle NICHT in dieselben Qualifizierungsfragen wie beim Ersterst-Anruf.
Gehe direkt zum Punkt."
```

---

## 3. Eskalation zu Human-Agent

### Eskalations-Trigger

Ava eskaliert automatisch zu einem menschlichen Agenten, wenn:
1. Lead wird aggressiv oder sehr emotional
2. Lead stellt rechtliche Fragen (Datenschutz, Vertraege)
3. Lead ist hochwertiger Senior-Kandidat (erkennbar an >5 Jahre Erfahrung + hohes Gehaltsinteresse)
4. Lead spricht eine Sprache ausser Deutsch/Bosnisch-Serbisch
5. Technisches Problem haelt an (>3 Versuche keine Antwort)

### Eskalations-Implementierung

```json
// Tool-Definition in vapi-agent-config.json (ergaenzen)
{
  "type": "function",
  "function": {
    "name": "escalate_to_human",
    "description": "Eskaliert das Gespraech an einen menschlichen Agenten wenn der Kandidat sehr wertvoll ist, rechtliche Fragen hat oder die Situation es erfordert.",
    "parameters": {
      "type": "object",
      "properties": {
        "reason": {
          "type": "string",
          "enum": ["high-value-candidate", "legal-question", "language-barrier", "technical-issue", "emotional-escalation"],
          "description": "Grund fuer die Eskalation"
        },
        "summary": {
          "type": "string",
          "description": "Kurze Zusammenfassung des Gespraechs fuer den menschlichen Agenten"
        },
        "urgency": {
          "type": "string",
          "enum": ["immediate", "within-1h", "same-day"],
          "description": "Dringlichkeit der Eskalation"
        }
      },
      "required": ["reason", "summary"]
    }
  }
}
```

### Eskalations-Uebergabe

```python
# Webhook Handler Ergaenzung fuer Eskalations-Tool-Calls
@app.post("/vapi/webhook")
async def vapi_webhook(request: Request):
    data = await request.json()
    event_type = data.get("message", {}).get("type", "unknown")

    if event_type == "tool-calls":
        tool_calls = data["message"].get("toolCallList", [])
        for tc in tool_calls:
            if tc["function"]["name"] == "escalate_to_human":
                args = json.loads(tc["function"]["arguments"])
                call_id = data["message"]["call"]["id"]

                # Eskalation protokollieren
                escalation = {
                    "timestamp": datetime.utcnow().isoformat(),
                    "call_id": call_id,
                    "reason": args["reason"],
                    "summary": args["summary"],
                    "urgency": args.get("urgency", "within-1h"),
                    "phone": data["message"]["call"]["customer"]["number"]
                }

                # In Eskalations-Queue schreiben
                with open("escalations/pending.jsonl", "a") as f:
                    f.write(json.dumps(escalation, ensure_ascii=False) + "\n")

                # Sofortige Benachrichtigung (SMS/Email an Step2Job Team)
                # send_sms_notification(escalation)  # eigene Implementierung
                print(f"ESKALATION: {args['reason']} - {args['summary'][:50]}")

                return {"results": [{"toolCallId": tc["id"], "result": "Escalation noted. Human agent will follow up."}]}

    return {"status": "ok"}
```

### Uebergabe-Script fuer menschliche Agenten

```
Wenn Eskalation eingeht:
1. escalations/pending.jsonl oeffnen
2. call_id im Vapi Dashboard aufrufen -> vollstaendiges Transkript laden
3. Lead in CRM aufrufen
4. Rueckruf innerhalb der angegebenen Dringlichkeit
5. Beginn mit: "Guten Tag [Name], ich bin [Menschlicher Agent] von Step2Job.
   Meine Kollegin Ava hat mir von unserem Gespraech berichtet..."
```

---

## 4. Fehlerbehandlung und Retry-Logik

### Fehler-Kategorien und Reaktionen

| Fehler | Beschreibung | Automatische Reaktion | Max. Retries |
|--------|-------------|----------------------|--------------|
| `customer-did-not-answer` | Klingelt, keine Abnahme | Retry nach 2h | 3x |
| `customer-busy` | Besetzt | Retry nach 30min | 2x |
| `voicemail` | Anrufbeantworter | Voicemail + Retry nach 24h | 1x |
| `pipeline-error` | Technischer Fehler | Sofort-Retry 1x, dann 1h | 2x |
| `exceeded-max-duration` | 6min Limit erreicht | Kein Retry, Outcome: timeout | 0x |
| `assistant-error` | OpenClaw Fehler | Retry nach 5min | 1x |
| `call-start-error-loop` | SIP-Probleme | 1h Pause, dann Retry | 2x |

### Retry-Implementation

```python
# retry_manager.py — Verwaltet Retry-Queue
import json
import time
from datetime import datetime, timedelta

RETRY_RULES = {
    "customer-did-not-answer": {"wait_hours": 2, "max_retries": 3},
    "customer-busy":           {"wait_hours": 0.5, "max_retries": 2},
    "voicemail":               {"wait_hours": 24, "max_retries": 1},
    "pipeline-error":          {"wait_hours": 0.08, "max_retries": 2},  # 5min
    "assistant-error":         {"wait_hours": 0.08, "max_retries": 1},
    "call-start-error-loop":   {"wait_hours": 1, "max_retries": 2},
}

def should_retry(call_log: dict, ended_reason: str) -> dict | None:
    """Bestimmt ob und wann ein Retry stattfinden soll."""
    rule = RETRY_RULES.get(ended_reason)
    if not rule:
        return None  # Kein Retry fuer diesen Grund

    retry_count = call_log.get("retry_count", 0)
    if retry_count >= rule["max_retries"]:
        return None  # Max Retries erreicht

    retry_time = datetime.utcnow() + timedelta(hours=rule["wait_hours"])
    return {
        "phone": call_log["lead"]["phone"],
        "lead": call_log["lead"],
        "retry_at": retry_time.isoformat(),
        "retry_count": retry_count + 1,
        "previous_call_id": call_log["call_id"],
        "previous_reason": ended_reason
    }

def process_retry_queue(queue_file: str = "retry_queue.jsonl"):
    """Verarbeitet faellige Retries."""
    now = datetime.utcnow()
    pending = []
    due = []

    if not os.path.exists(queue_file):
        return

    with open(queue_file) as f:
        for line in f:
            entry = json.loads(line)
            retry_at = datetime.fromisoformat(entry["retry_at"])
            if retry_at <= now:
                due.append(entry)
            else:
                pending.append(entry)

    if due:
        print(f"{len(due)} Retries faellig, starte Anrufe...")
        for entry in due:
            # Anruf starten
            start_call(entry["lead"])
            time.sleep(3)

    # Verbliebene zurueckschreiben
    with open(queue_file, "w") as f:
        for entry in pending:
            f.write(json.dumps(entry, ensure_ascii=False) + "\n")

    print(f"{len(pending)} Retries noch ausstehend")
```

### Retry-Queue ausfuehren (cron-basiert)

```bash
# Cron-Job alle 30 Minuten
# */30 * * * * cd /pfad/zum/callcenter && export $(grep -v '^#' .env | xargs) && python3 retry_manager.py

# Manuell ausfuehren:
python3 -c "
import retry_manager
retry_manager.process_retry_queue()
"
```

### Fehlerrate ueberwachen

```bash
# Fehlerrate letzter Stunde pruefen
curl -s "https://api.vapi.ai/call?limit=50" \
  -H "Authorization: Bearer $VAPI_API_KEY" | \
  python3 -c "
import sys, json
data = json.load(sys.stdin)
errors = [c for c in data if c.get('endedReason', '').endswith('error')]
error_rate = len(errors) / max(len(data), 1) * 100
print(f'Fehlerrate: {error_rate:.1f}% ({len(errors)}/{len(data)} Anrufe)')
if error_rate > 20:
    print('WARNUNG: Fehlerrate >20% - System pruefen!')
"
```

---

## 5. DSGVO-Compliance Workflow

### Einwilligungsprotokoll

Jedes Gespraech muss protokolliert werden. Ava fragt aktiv nach Einwilligung:

```
Vor der Datenspeicherung:
"Ich moechte Sie kurz darauf hinweisen, dass ich Ihre Angaben notiere,
um Ihnen passende Stellenangebote zu machen. Sind Sie damit einverstanden?
Ihre Daten werden gemaess DSGVO behandelt und nicht an Dritte weitergegeben."

Wenn JA: Normale Datenerfassung
Wenn NEIN: Nur minimale Daten (Outcome: declined-data-processing) speichern
```

### Loeschanfragen verarbeiten

```bash
# Lead-Daten loeschen (wenn Anfrage eingeht)
LEAD_PHONE="+4915123456789"

# Aus calls_log entfernen
python3 -c "
import json
PHONE = '$LEAD_PHONE'
with open('calls_log.jsonl') as f:
    lines = f.readlines()
kept = [l for l in lines if PHONE not in l]
with open('calls_log.jsonl', 'w') as f:
    f.writelines(kept)
print(f'Entfernt: {len(lines)-len(kept)} Eintraege mit {PHONE}')
"

# Aus Outcomes entfernen
for file in outcomes/*.jsonl; do
  python3 -c "
import json, sys
PHONE = '$LEAD_PHONE'
with open('$file') as f:
    lines = f.readlines()
kept = [l for l in lines if PHONE not in l]
with open('$file', 'w') as f:
    f.writelines(kept)
if len(lines) != len(kept):
    print(f'$file: {len(lines)-len(kept)} Eintraege geloescht')
"
done

echo "Datenloesch-Anfrage fuer $LEAD_PHONE abgeschlossen"
```
