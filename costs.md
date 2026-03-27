# Kostenanalyse — Vapi + OpenClaw AI-Callcenter

## Preisstruktur (Stand: Maerz 2026)

### Vapi Pricing

| Komponente | Preis | Einheit | Anmerkung |
|------------|-------|---------|-----------|
| Vapi Platform Fee | 0.05 USD | pro Minute | Alle Anrufe, unabhaengig vom SIP-Provider |
| Eigener SIP (BYO) | 0.00 USD | - | Keine Aufschlag auf Telefonie-Kosten |
| Vapi-verwalteter SIP | Via Twilio | pro Minute | Wenn NICHT BYO SIP |
| Deepgram STT | Inklusive | - | Im Vapi-Preis enthalten |
| ElevenLabs TTS | Separat | pro Zeichen | Eigener ElevenLabs-Account erforderlich |
| Vapi native TTS | Inklusive | - | Kostenlose Alternative zu ElevenLabs |
| Webhook-Calls | Kostenlos | - | |
| API-Calls | Kostenlos | - | Anrufe erstellen/managen |

Vapi Free Tier: 10 USD Startguthaben, danach Pay-as-you-go.

### Sipgate Pricing (Variante A)

| Leistung | Preis | Anmerkung |
|----------|-------|-----------|
| Outbound DE Festnetz | 0,006 EUR/min | Sipgate Team |
| Outbound DE Mobil | 0,016 EUR/min | Sipgate Team |
| Outbound BA/RS/HR | 0,020-0,040 EUR/min | Balkan-Nummern |
| Inbound (Sipgate-Nr.) | 0,004 EUR/min | Eingehende Anrufe |
| Monatliche Grundgebuehr | 0 EUR | SIP-Clients kostenfrei |
| Rufnummer (DE) | 0-9,90 EUR/mo | Je nach Paket |

### Telnyx Pricing (Variante B)

| Leistung | Preis (USD) | EUR-Aequivalent | Anmerkung |
|----------|-------------|-----------------|-----------|
| Outbound DE Festnetz | 0.0040/min | ~0.0037 EUR/min | Tier-1 Rate * |
| Outbound DE Mobil | 0.0180/min | ~0.0167 EUR/min | |
| Outbound BA | 0.0220/min | ~0.0204 EUR/min | |
| Outbound RS | 0.0200/min | ~0.0185 EUR/min | |
| Inbound | 0.0020/min | ~0.0019 EUR/min | |
| DID DE Nummer | 1.00/Monat | ~0.93 EUR | |
| Startguthaben Pflicht | 20.00 | ~18.60 EUR | Einmalig |

\* Preis vor Go-Live via Telnyx Rate Sheet verifizieren: https://telnyx.com/pricing/voice-api

### ElevenLabs TTS (optional)

| Plan | Preis | Zeichen/Monat | Anmerkung |
|------|-------|---------------|-----------|
| Free | 0 USD | 10.000 | Nur fuer Tests |
| Starter | 5 USD/mo | 30.000 | Ca. 30 Min Sprachausgabe |
| Creator | 22 USD/mo | 100.000 | Ca. 100 Min Sprachausgabe |
| Pro | 99 USD/mo | 500.000 | Ab ~500 Min/Monat |

**Hinweis:** Vapi native TTS ist kostenlos und fuer den Einstieg ausreichend. ElevenLabs empfohlen ab groeserem Volumen fuer natuerlichere Stimme.

### OpenClaw / Claude API (laufend durch OpenClaw)

| Modell | Input | Output | Anmerkung |
|--------|-------|--------|-----------|
| claude-sonnet-4-6 | 3.00 USD/1M Token | 15.00 USD/1M Token | Produktions-Modell |
| claude-haiku | 0.25 USD/1M Token | 1.25 USD/1M Token | Budget-Option |

Pro Gespraech (3 Min): ca. ~1.500-3.000 Input + ~500-1.000 Output Token.
Kosten pro Gespraech bei Sonnet: ~0.005-0.009 USD + ~0.008-0.015 USD = ~0.013-0.024 USD

---

## Kosten pro Minute — Direktvergleich

### Szenario: Outbound DE Festnetz, 3 Minuten Gespraech

| Kostenart | Variante A (Sipgate) | Variante B (Telnyx) |
|-----------|---------------------|---------------------|
| Vapi Platform | 0.15 USD (0.05x3) | 0.15 USD (0.05x3) |
| Telefonie | 0.018 EUR (0.006x3) | 0.012 USD (0.004x3) |
| Claude API (Sonnet) | ~0.019 USD | ~0.019 USD |
| ElevenLabs TTS | ~0.003 USD (Starter) | ~0.003 USD (Starter) |
| **Gesamt/Gespraech** | **~0.19 USD** | **~0.184 USD** |

### Kosten pro Minute (alle Komponenten)

| Komponente | Variante A | Variante B |
|------------|-----------|-----------|
| Vapi Platform | 0.050 USD | 0.050 USD |
| Telefonie (Festnetz DE) | 0.006 EUR (~0.006 USD) | 0.004 USD |
| Claude Sonnet | ~0.006 USD | ~0.006 USD |
| ElevenLabs (Starter) | ~0.001 USD | ~0.001 USD |
| **Total/Minute** | **~0.063 USD** | **~0.061 USD** |

---

## Kosten pro 1.000 Anrufe

### Annahmen
- Durchschnittliche Gespraechsdauer: 3 Minuten
- AMD-Anteil (Voicemail/kein Abnehmer): 40% (kein Gespraech = 0 Min)
- Effektive Gespraeche: 600 (60%)
- Durchschn. Gespraeche-Minuten: 600 x 3 = 1.800 Minuten
- AMD-Anrufe (1 Minute Overhead): 400 x 1 = 400 Minuten
- **Gesamtminuten: 2.200 Minuten**

### Variante A: Sipgate

| Kostenart | Berechnung | Kosten |
|-----------|-----------|--------|
| Vapi Platform | 2.200 min x 0.05 USD | 110.00 USD |
| Sipgate Festnetz | 2.200 min x 0.006 EUR | 13.20 EUR |
| Claude Sonnet | 1.800 Gespraechs-min x 0.006 USD | 10.80 USD |
| ElevenLabs | 1.800 min x 0.001 USD | 1.80 USD |
| **Gesamt** | | **~136.80 USD** |
| **Pro Anruf** | | **~0.14 USD** |
| **Pro Gespraech** | | **~0.23 USD** |

### Variante B: Telnyx

| Kostenart | Berechnung | Kosten |
|-----------|-----------|--------|
| Vapi Platform | 2.200 min x 0.05 USD | 110.00 USD |
| Telnyx Festnetz | 2.200 min x 0.004 USD | 8.80 USD |
| Claude Sonnet | 1.800 Gespraechs-min x 0.006 USD | 10.80 USD |
| ElevenLabs | 1.800 min x 0.001 USD | 1.80 USD |
| **Gesamt** | | **~131.40 USD** |
| **Pro Anruf** | | **~0.13 USD** |
| **Pro Gespraech** | | **~0.22 USD** |

**Ersparnis Telnyx vs. Sipgate bei 1.000 Anrufen: ~5.40 USD (4%)**

---

## Monatliche Kosten bei verschiedenen Volumina

### Berechnung: 5 Tage/Woche, 8 Std/Tag aktiv

| Kampagne | Anrufe/Mo | Minuten/Mo | Variante A | Variante B | Differenz |
|----------|-----------|-----------|-----------|-----------|-----------|
| Klein (Pilot) | 500 | 1.100 | ~68 USD | ~66 USD | ~2 USD |
| Mittel | 2.000 | 4.400 | ~274 USD | ~263 USD | ~11 USD |
| Gross | 5.000 | 11.000 | ~684 USD | ~657 USD | ~27 USD |
| Enterprise | 20.000 | 44.000 | ~2.736 USD | ~2.630 USD | ~106 USD |

**Fixkosten monatlich (nicht enthalten in obiger Tabelle):**
- Sipgate Nummer: ~0-9.90 EUR/Mo (je nach Paket)
- Telnyx Nummer: ~1.00 USD/Mo pro Nummer
- ElevenLabs Starter: 5.00 USD/Mo (ab 30 Min TTS aktiv)
- VPS fuer Reverse Proxy (Produktion): ~4-10 USD/Mo

---

## Break-Even-Analyse

### Wann rechnet sich Telnyx gegenueber Sipgate?

Fixkosten Telnyx (Einmalig): ~20 USD Startguthaben (nicht Verlust, wird verbraucht)
KYC-Zeit: 1-3 Werktage (Opportunitaetskosten)

Telnyx spart ab sofort pro Minute ~0.002 USD gegenueber Sipgate.
Bei 1.000 Minuten/Monat: 2 USD/Mo Ersparnis.

**Break-Even: Sofort** (kein negativer Break-even, da keine Fixkosten)

### KI-Callcenter vs. Menschlicher Agent

Annahmen:
- Menschlicher Agent: 2.500 EUR/Monat brutto
- Menschlicher Agent schafft: 50 Anrufe/Tag, 1.000 Anrufe/Monat
- KI-System (Variante B, 1.000 Anrufe): ~131 USD (~122 EUR)

| Vergleich | Menschlich | KI (Variante B) | Ersparnis |
|-----------|-----------|-----------------|-----------|
| 1.000 Anrufe/Mo | 2.500 EUR | ~122 EUR | ~2.378 EUR (95%) |
| 5.000 Anrufe/Mo | 12.500 EUR (5 Agenten) | ~657 USD (~610 EUR) | ~11.890 EUR (95%) |

**Break-Even KI vs. Mensch: 1 Monat** (Ersteinrichtung ca. 1-2 Tage Aufwand)

---

## Kostenoptimierungs-Tipps

### 1. Claude Haiku statt Sonnet verwenden

Fuer einfache Qualifizierungsgespraeche ist Haiku ausreichend:

```json
// In vapi-agent-config.json aendern:
{
  "model": {
    "model": "openclaw/ava-haiku"
  }
}
```

Ersparnis: ~70% bei LLM-Kosten (0.006 USD/min -> 0.0018 USD/min)
Qualitaet: Ausreichend fuer strukturierte Gespraeche mit klarem Script

Empfehlung: Haiku fuer Massenanrufe, Sonnet fuer Senior-Kandidaten (priority=high)

### 2. machineDetectionAction: hangup

Bei hohem Voicemail-Anteil sofort auflegen statt Nachricht hinterlassen:

```json
"machineDetectionAction": "hangup"
```

Ersparnis: ~2-3 Minuten Vapi-Kosten pro Voicemail-Anruf
Nachteil: Keine Voicemail-Nachrichten

### 3. Vapi native TTS statt ElevenLabs

Fuer den Start ohne ElevenLabs-Kosten:

```json
"voice": {
  "provider": "vapi",
  "voiceId": "jennifer"
}
```

Ersparnis: 5-22 USD/Monat ElevenLabs-Abo
Qualitaet: Etwas weniger natuerlich, fuer B2B-Anrufe akzeptabel

### 4. Anrufzeiten optimieren

Beste Zeiten fuer DE-Kandidaten (weniger no-answer = weniger Retry-Kosten):
- Dienstag-Donnerstag 10:00-12:00 und 14:00-16:30 Uhr
- Vermeiden: Montag 8-9h, Freitag 15h+, Mittagspause 12-13h

```python
# In campaign_launcher.py: Zeitpruefung einbauen
from datetime import datetime

def is_call_allowed():
    now = datetime.now()
    hour = now.hour
    weekday = now.weekday()  # 0=Mo, 4=Fr

    if weekday >= 5:  # Wochenende
        return False
    if not (10 <= hour < 12 or 14 <= hour < 17):
        return False
    return True
```

### 5. Kampagnen-Batching statt Einzelanrufe

Starte Kampagnen in Batches von 50-100 Anrufen, nicht einzeln:
- Reduziert API-Overhead
- Ermoeglicht bessere Fehler-Erkennung
- Vapi-Rate-Limit: 100 concurrent calls (beachten)

### 6. Deepgram-Sprache korrekt setzen

Falsche Spracheinstellung erhoehte Transkriptionsfehler und laengere Gespraeche:

```json
"transcriber": {
  "language": "de",  // fuer deutsche Anrufe
  "languageDetectionEnabled": false  // ausschalten wenn Sprache bekannt
}
```
Spart Tokens durch korrektere Transkription (weniger Korrekturen noetig).

---

## Kostenschaetzung fuer Step2Job Pilotphase

### Annahmen Pilotphase (4 Wochen)
- 100 Anrufe/Woche = 400 Anrufe gesamt
- 60% Verbindungsrate = 240 Gespraeche
- 3 Min durchschn. Gespraechsdauer
- Sprachen: 70% DE Festnetz, 30% DE Mobil
- Variante A (Sipgate, sofortiger Start)

| Kostenart | Berechnung | Betrag |
|-----------|-----------|--------|
| Vapi Platform | 880 min x 0.05 USD | 44.00 USD |
| Sipgate Festnetz | 616 min x 0.006 EUR | 3.70 EUR |
| Sipgate Mobil | 264 min x 0.016 EUR | 4.22 EUR |
| Claude Sonnet | 720 Gesp.-min x 0.006 USD | 4.32 USD |
| ElevenLabs Free | 0 (10k Zeichen reicht) | 0 USD |
| **Gesamtkosten Pilot** | | **~56 USD + ~8 EUR** |
| **Kosten pro Anruf** | | **~0.16 USD** |
| **Kosten pro Gespraech** | | **~0.25 USD** |

Pilotphase-Budget-Empfehlung: 100 USD gesamt (grosszuegig fuer Fehler/Retries).
