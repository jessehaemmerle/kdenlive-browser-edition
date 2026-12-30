# Kdenlive im Browser – Entwurf

Stand: 2026-12-30 · freigegeben von Jesse im Chat („Entwurf bauen“)

## Absicht

Das echte Kdenlive, gebaut aus dem KDE-Quellcode, läuft in einem Docker-Container
und wird im Browser-Tab bedient. Zweck (Annahme, nicht widersprochen): ein selbst
gehosteter Schnittplatz auf Server, NAS oder starkem Rechner, nutzbar von jedem
Gerät ohne Installation.

## Ziele

- `docker compose up -d`, dann `https://localhost:3001` öffnen, anmelden, schneiden.
- Bild **und Ton** im Browser, Zwischenablage, Datei-Upload/-Download.
- Kdenlive wird aus dem Quellcode gebaut (Standard: `invent.kde.org`), Version fest
  eingestellt und per Build-Parameter änderbar.
- Videos, Projekte und Einstellungen überleben Neustarts und Updates.
- Nachweis: Image bauen, im Browser öffnen, Clip importieren, schneiden,
  exportieren, Ergebnisdatei prüfen.

## Nicht-Ziele

- Mehrbenutzerbetrieb.
- Betrieb direkt am offenen Internet (gedacht: Heimnetz, VPN oder Reverse-Proxy).
- Übersetzung nach WebAssembly oder ein Neuschreiben als Web-App.

## Anti-Ziele

- Ein Image, das nur ein Distributionspaket installiert – dann wäre es kein Build
  „aus dem Code“.
- Ein Container, der startet, aber in dem Export oder Ton nicht funktionieren.

## Randbedingungen

- Kdenlive v26.12.0 verlangt Qt ≥ 6.10, KDE Frameworks ≥ 6.21, KDDockWidgets ≥ 2.4,
  OpenTimelineIO und MLT ≥ 7.42.
- Ubuntu 26.04 liefert Qt 6.10.2, KF 6.24, KDDockWidgets 2.4.0, OTIO 0.18.1, FFmpeg 8 –
  aber nur MLT 7.36.1. MLT muss also mitgebaut werden.
- Die Entwicklungsumgebung erreicht `invent.kde.org` nicht; zum Testen wird der
  offizielle Mirror `github.com/KDE/kdenlive` per Build-Parameter gesetzt.

## Ansätze

1. **Fertiges Image `linuxserver/kdenlive` per Compose-Datei.** In Minuten fertig,
   aber aus einem Arch-Paket, nicht aus dem Code. Verworfen: verfehlt „Nimm den Code“.
2. **Eigener Build + VNC (TigerVNC/noVNC).** Einfach und komplett aus Ubuntu-Paketen,
   aber kein Ton und ruckelnde Vorschau. Verworfen: für Videoschnitt zu schwach.
3. **Eigener Build auf dem linuxserver-Selkies-Basisimage (Ubuntu 26.04).** Streaming
   mit Ton, Zwischenablage, Dateitransfer, Anmeldung und HTTPS sind erprobt
   vorhanden; unser Beitrag ist der Quellcode-Build von MLT und Kdenlive.
   **Gewählt** (Jesse hat das Wie mir überlassen; meine Entscheidung).
4. **WebAssembly-Port.** Unrealistisch: MLT, FFmpeg, KDE Frameworks, Threads,
   Dateizugriff. Verworfen.

## Entwurf

- **Image, zweistufig.** Stufe 1 (`ubuntu:26.04`) baut MLT `v7.42.0` und Kdenlive
  `v26.12.0` mit Präfix `/usr` in ein Staging-Verzeichnis. Stufe 2
  (`lsiobase/selkies:ubunturesolute`) installiert nur Laufzeitpakete, kopiert
  das Staging-Verzeichnis nach `/` und startet Kdenlive als einzige Anwendung
  im Vollbild. (Ursprünglich `/opt/kdenlive`; mit `/usr` finden Qt, KDE und MLT
  ihre Plugins ohne Sonderkonfiguration.)
- **Build-Parameter:** `KDENLIVE_REPO`, `KDENLIVE_REF`, `MLT_REPO`, `MLT_REF`.
- **Bedienung:** Ports 3000 (HTTP) und 3001 (HTTPS, selbstsigniert). Benutzer und
  Passwort aus `.env`.
- **Daten:** `./config` → `/config` (Einstellungen, Projekte), `./media` → `/media`
  (Videos, Exporte).
- **Leistung:** CPU-Rendering als Standard; GPU-Durchreichung als dokumentierte Option.
- **Nachweis:** Smoke-Test-Skript (Version, Render per `melt`, HTTP-Erreichbarkeit),
  Browser-Test mit Screenshot, GitHub-Actions-Workflow, der Image baut und
  Smoke-Test fährt.
- **Dokumentation:** deutsche README.

## Dem Umsetzenden überlassen

- Genaue Paketlisten (Build und Laufzeit), ermittelt am tatsächlichen Build.
- Ob Zusatzpakete (frei0r, LADSPA, Whisper/VOSK-Sprachmodelle) ins Image kommen:
  Effekte ja, Sprachmodelle nein (Größe).
- Mechanik des Autostarts innerhalb des Basisimages.
