#!/usr/bin/env python3
"""
campaign.py — Outbound-Kampagnen Script fuer Vapi + OpenClaw Callcenter
Step2Job GmbH

Liest leads.csv, startet sequenzielle Outbound-Anrufe mit Rate-Limit,
Retry-Logik bei HTTP 429 und persistiert Ergebnisse in campaign_results_DATUM.csv.

Usage:
    python3 campaign.py leads.csv
    python3 campaign.py leads.csv --delay 10
    python3 campaign.py leads.csv --dry-run
    python3 campaign.py leads.csv --delay 3 --dry-run

CSV-Format (erste Zeile = Header):
    phone,name,company
    +4915123456789,Max Mustermann,Acme GmbH
    +4930987654321,Erika Muster,Beispiel AG

Ergebnis-CSV (campaign_results_DATUM.csv):
    phone,name,company,call_id,status,error,timestamp
"""

from __future__ import annotations

import argparse
import csv
import json
import logging
import os
import sys
import time
from datetime import datetime
from pathlib import Path
from typing import Optional
import urllib.request
import urllib.error


# ---------------------------------------------------------------------------
# Logging konfigurieren
# ---------------------------------------------------------------------------
LOG_FORMAT = "%(asctime)s [%(levelname)s] %(message)s"
logging.basicConfig(
    level=logging.INFO,
    format=LOG_FORMAT,
    handlers=[
        logging.StreamHandler(sys.stdout),
        logging.FileHandler("campaign.log", encoding="utf-8"),
    ],
)
logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# .env.local laden (ohne externe Abhaengigkeiten)
# ---------------------------------------------------------------------------
def load_env_local(path: str = ".env.local") -> dict[str, str]:
    """Laedt Key=Value Paare aus .env.local Datei."""
    env_vars: dict[str, str] = {}
    env_path = Path(path)

    if not env_path.exists():
        # Versuche im selben Verzeichnis wie das Script
        script_dir = Path(__file__).parent
        env_path = script_dir / ".env.local"

    if not env_path.exists():
        logger.warning(f".env.local nicht gefunden unter: {path}")
        return env_vars

    with open(env_path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            if "=" not in line:
                continue
            key, _, value = line.partition("=")
            key = key.strip()
            value = value.strip()
            env_vars[key] = value

    logger.info(f".env.local geladen: {env_path} ({len(env_vars)} Variablen)")
    return env_vars


# ---------------------------------------------------------------------------
# Konfiguration
# ---------------------------------------------------------------------------
class Config:
    """Konfiguration aus ENV-Variablen."""

    def __init__(self, env: dict[str, str]) -> None:
        # ENV-Variablen haben Vorrang vor .env.local
        def get(key: str) -> str:
            return os.environ.get(key, env.get(key, ""))

        self.vapi_api_key: str = get("VAPI_API_KEY")
        self.vapi_assistant_id: str = get("VAPI_ASSISTANT_ID")
        self.vapi_phone_number_id: str = get("VAPI_PHONE_NUMBER_ID")
        self.vapi_base_url: str = "https://api.vapi.ai"

    def validate(self) -> list[str]:
        """Gibt Liste fehlender Pflicht-Variablen zurueck."""
        missing: list[str] = []
        if not self.vapi_api_key:
            missing.append("VAPI_API_KEY")
        if not self.vapi_assistant_id:
            missing.append("VAPI_ASSISTANT_ID")
        if not self.vapi_phone_number_id:
            missing.append("VAPI_PHONE_NUMBER_ID")
        return missing


# ---------------------------------------------------------------------------
# Lead Datenklasse
# ---------------------------------------------------------------------------
class Lead:
    """Repraesentiert einen Anruf-Lead aus der CSV."""

    def __init__(self, phone: str, name: str = "", company: str = "") -> None:
        self.phone = phone.strip()
        self.name = name.strip()
        self.company = company.strip()

    def __repr__(self) -> str:
        return f"Lead(phone={self.phone!r}, name={self.name!r}, company={self.company!r})"

    def is_valid_e164(self) -> bool:
        """Prueft ob Telefonnummer im E.164-Format ist."""
        import re
        return bool(re.match(r"^\+[1-9][0-9]{6,14}$", self.phone))


# ---------------------------------------------------------------------------
# Vapi API Client
# ---------------------------------------------------------------------------
class VapiClient:
    """Minimaler Vapi API Client ohne externe Abhaengigkeiten."""

    RETRY_STATUS_CODES = {429, 503}
    MAX_RETRIES = 3
    RETRY_BACKOFF_SECONDS = [5, 15, 30]

    def __init__(self, config: Config) -> None:
        self.config = config
        self.base_url = config.vapi_base_url

    def _make_request(
        self,
        method: str,
        endpoint: str,
        body: Optional[dict] = None,
    ) -> tuple[int, dict]:
        """
        Fuehrt HTTP-Request aus. Gibt (http_code, response_body) zurueck.
        Kein Retry in dieser Methode — wird in call_lead() behandelt.
        """
        url = f"{self.base_url}{endpoint}"
        headers = {
            "Authorization": f"Bearer {self.config.vapi_api_key}",
            "Content-Type": "application/json",
        }

        data: Optional[bytes] = None
        if body is not None:
            data = json.dumps(body).encode("utf-8")

        req = urllib.request.Request(url, data=data, headers=headers, method=method)

        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                response_body = json.loads(resp.read().decode("utf-8"))
                return resp.status, response_body
        except urllib.error.HTTPError as e:
            try:
                error_body = json.loads(e.read().decode("utf-8"))
            except Exception:
                error_body = {"error": str(e)}
            return e.code, error_body

    def call_lead(self, lead: Lead) -> tuple[Optional[str], str, Optional[str]]:
        """
        Startet Outbound-Anruf fuer einen Lead.

        Gibt (call_id, status, error_message) zurueck.
        - Erfolg: (call_id, "queued", None)
        - Fehler: (None, "error", "Fehlermeldung")
        """
        payload = {
            "type": "outboundPhoneCall",
            "phoneNumber": {
                "number": lead.phone,
            },
            "assistantId": self.config.vapi_assistant_id,
            "phoneNumberId": self.config.vapi_phone_number_id,
        }

        # Metadaten anfuegen falls vorhanden
        if lead.name or lead.company:
            payload["metadata"] = {
                "name": lead.name,
                "company": lead.company,
            }

        for attempt in range(self.MAX_RETRIES):
            logger.debug(
                f"  API-Call Versuch {attempt + 1}/{self.MAX_RETRIES} fuer {lead.phone}"
            )

            http_code, body = self._make_request("POST", "/call", payload)

            if 200 <= http_code < 300:
                call_id = body.get("id", "unbekannt")
                status = body.get("status", "queued")
                return call_id, status, None

            if http_code in self.RETRY_STATUS_CODES and attempt < self.MAX_RETRIES - 1:
                wait = self.RETRY_BACKOFF_SECONDS[attempt]
                logger.warning(
                    f"  HTTP {http_code} (Rate-Limit/Unavailable) — "
                    f"Warte {wait}s vor Versuch {attempt + 2}..."
                )
                time.sleep(wait)
                continue

            # Fehler ohne Retry
            error_msg = body.get("message") or body.get("error") or f"HTTP {http_code}"
            return None, "error", error_msg

        return None, "error", f"Max Retries ({self.MAX_RETRIES}) erreicht"


# ---------------------------------------------------------------------------
# CSV laden
# ---------------------------------------------------------------------------
def load_leads(csv_path: str) -> list[Lead]:
    """
    Laedt Leads aus CSV-Datei.
    Erwartet Header-Zeile: phone,name,company (name und company optional).
    """
    leads: list[Lead] = []
    path = Path(csv_path)

    if not path.exists():
        logger.error(f"CSV-Datei nicht gefunden: {csv_path}")
        sys.exit(1)

    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)

        if reader.fieldnames is None or "phone" not in reader.fieldnames:
            logger.error(
                f"CSV-Datei muss eine 'phone' Spalte haben. "
                f"Gefundene Spalten: {reader.fieldnames}"
            )
            sys.exit(1)

        for i, row in enumerate(reader, start=2):  # Zeile 1 = Header
            phone = row.get("phone", "").strip()
            if not phone:
                logger.warning(f"  Zeile {i}: Leere Telefonnummer — uebersprungen")
                continue

            lead = Lead(
                phone=phone,
                name=row.get("name", ""),
                company=row.get("company", ""),
            )

            if not lead.is_valid_e164():
                logger.warning(
                    f"  Zeile {i}: Ungueltige E.164-Nummer: {phone!r} — uebersprungen. "
                    f"Format: +49XXXXXXXXXX"
                )
                continue

            leads.append(lead)

    logger.info(f"{len(leads)} gueltiger Lead(s) geladen aus: {csv_path}")
    return leads


# ---------------------------------------------------------------------------
# Ergebnis-CSV schreiben
# ---------------------------------------------------------------------------
def write_results(
    results: list[dict],
    output_path: str,
) -> None:
    """Schreibt Kampagnen-Ergebnisse in CSV-Datei."""
    fieldnames = ["phone", "name", "company", "call_id", "status", "error", "timestamp"]

    with open(output_path, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(results)

    logger.info(f"Ergebnisse gespeichert: {output_path}")


# ---------------------------------------------------------------------------
# Hauptkampagne
# ---------------------------------------------------------------------------
def run_campaign(
    leads: list[Lead],
    client: VapiClient,
    delay_seconds: float,
    dry_run: bool,
) -> list[dict]:
    """
    Fuehrt Kampagne durch: ruft jeden Lead an, wartet zwischen Anrufen.

    Gibt Liste von Ergebnis-Dicts zurueck.
    """
    results: list[dict] = []
    total = len(leads)
    success_count = 0
    error_count = 0

    logger.info(
        f"Starte Kampagne: {total} Lead(s), "
        f"Delay: {delay_seconds}s, "
        f"Dry-Run: {dry_run}"
    )
    print(f"\n{'='*60}")
    print(f"  Kampagne gestartet: {total} Leads")
    print(f"  Delay: {delay_seconds}s zwischen Anrufen")
    if dry_run:
        print(f"  MODUS: DRY-RUN (keine echten Anrufe)")
    print(f"{'='*60}\n")

    for idx, lead in enumerate(leads, start=1):
        timestamp = datetime.now().isoformat()
        progress = f"[{idx}/{total}]"

        print(f"{progress} {lead.phone}  {lead.name}  {lead.company}")

        if dry_run:
            logger.info(f"  [DRY-RUN] Wuerde anrufen: {lead}")
            result = {
                "phone": lead.phone,
                "name": lead.name,
                "company": lead.company,
                "call_id": f"dry-run-{idx}",
                "status": "dry-run",
                "error": "",
                "timestamp": timestamp,
            }
            results.append(result)
            success_count += 1

            # Kurze Pause auch im Dry-Run (optisch)
            if idx < total:
                time.sleep(min(delay_seconds, 1.0))
            continue

        # Echter Anruf
        call_id, status, error = client.call_lead(lead)

        if call_id:
            logger.info(f"  OK — Call ID: {call_id}, Status: {status}")
            success_count += 1
        else:
            logger.error(f"  FEHLER — {error}")
            error_count += 1

        result = {
            "phone": lead.phone,
            "name": lead.name,
            "company": lead.company,
            "call_id": call_id or "",
            "status": status,
            "error": error or "",
            "timestamp": timestamp,
        }
        results.append(result)

        # Delay zwischen Anrufen (ausser nach letztem)
        if idx < total:
            logger.debug(f"  Warte {delay_seconds}s vor naechstem Anruf...")
            time.sleep(delay_seconds)

    # Zusammenfassung
    print(f"\n{'='*60}")
    print(f"  Kampagne beendet:")
    print(f"  Erfolgreich: {success_count}")
    print(f"  Fehler:      {error_count}")
    print(f"  Gesamt:      {total}")
    print(f"{'='*60}\n")

    logger.info(
        f"Kampagne beendet: {success_count} OK, {error_count} Fehler, {total} gesamt"
    )
    return results


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Outbound-Kampagnen Script fuer Vapi + OpenClaw Callcenter",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Beispiele:
  python3 campaign.py leads.csv
  python3 campaign.py leads.csv --delay 10
  python3 campaign.py leads.csv --dry-run
  python3 campaign.py leads.csv --delay 3 --dry-run

CSV-Format (erste Zeile = Header):
  phone,name,company
  +4915123456789,Max Mustermann,Acme GmbH
        """,
    )
    parser.add_argument(
        "csv_file",
        help="Pfad zur Leads-CSV Datei (phone,name,company)",
    )
    parser.add_argument(
        "--delay",
        type=float,
        default=5.0,
        metavar="SEKUNDEN",
        help="Verzoegerung zwischen Anrufen in Sekunden (default: 5)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        default=False,
        help="Zeigt was gemacht wuerde, ohne echte Anrufe zu starten",
    )
    parser.add_argument(
        "--env-file",
        default=".env.local",
        metavar="PFAD",
        help="Pfad zur .env.local Datei (default: .env.local)",
    )
    parser.add_argument(
        "--output",
        default="",
        metavar="PFAD",
        help="Ausgabe-CSV Pfad (default: campaign_results_DATUM.csv)",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()

    # .env.local laden
    env = load_env_local(args.env_file)
    config = Config(env)

    # Konfiguration validieren (ausser im dry-run)
    if not args.dry_run:
        missing = config.validate()
        if missing:
            logger.error(f"Fehlende Konfiguration: {', '.join(missing)}")
            logger.error(
                "Fuehre zuerst './install.sh' aus oder setze ENV-Variablen."
            )
            sys.exit(1)
    else:
        logger.info("Dry-Run: Konfigurationsvalidierung uebersprungen")

    # Leads laden
    leads = load_leads(args.csv_file)
    if not leads:
        logger.error("Keine gueltigen Leads gefunden. Abbruch.")
        sys.exit(1)

    # Output-Pfad bestimmen
    output_path = args.output
    if not output_path:
        date_str = datetime.now().strftime("%Y%m%d_%H%M%S")
        output_path = f"campaign_results_{date_str}.csv"

    # Kampagne starten
    client = VapiClient(config)
    results = run_campaign(
        leads=leads,
        client=client,
        delay_seconds=args.delay,
        dry_run=args.dry_run,
    )

    # Ergebnisse speichern
    write_results(results, output_path)
    print(f"Ergebnisse: {output_path}")
    print(f"Log:        campaign.log")


if __name__ == "__main__":
    main()
