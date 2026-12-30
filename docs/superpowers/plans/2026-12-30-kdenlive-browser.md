# Kdenlive im Browser Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ein Docker-Image, das Kdenlive v26.12.0 und MLT v7.42.0 aus dem Quellcode baut und im Browser bedienbar macht.

**Architecture:** Zweistufiges Dockerfile. Stufe `build` (ubuntu:26.04) kompiliert MLT und Kdenlive mit Präfix `/usr` in ein Staging-Verzeichnis `/out` und leitet aus den gebauten Binärdateien die Liste der Laufzeitpakete ab. Stufe 2 (lsiobase/selkies:ubunturesolute) installiert diese Pakete, kopiert `/out` nach `/` und startet Kdenlive über die Autostart-Datei des Basisimages.

**Tech Stack:** Docker/BuildKit, Ubuntu 26.04, CMake/Ninja, Qt 6.10, KDE Frameworks 6.24, Selkies (linuxserver-Basisimage), Bash, Playwright (nur Test), GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-30-kdenlive-browser-design.md`

## Global Constraints

- Kdenlive `v26.12.0`, MLT `v7.42.0`; beide per Build-Parameter änderbar.
- Standardquelle Kdenlive: `https://invent.kde.org/multimedia/kdenlive.git`.
- Basis: `ubuntu:26.04` (Build), `lsiobase/selkies:ubunturesolute` (Laufzeit).
- Ports 3000 (HTTP) und 3001 (HTTPS); Daten in `/config` und `/media`.
- Kein Distributionspaket `kdenlive`, `melt` oder `libmlt*` im Image.
- Kein Passwort ⇒ Container startet per Compose nicht.

## Review Focus

1. **Bestehendes `/config` aus älterem Image:** Das Basisimage kopiert die Autostart-Datei nur beim ersten Start. Nach einem Image-Update muss trotzdem das neue Kdenlive starten → Autostart ruft nur `/usr/local/bin/kdenlive-session` auf (Task 2, Smoke-Test startet zweimal mit demselben `/config`).
2. **Kdenlive wird geschlossen oder stürzt ab:** Der Nutzer sähe einen leeren Bildschirm → `kdenlive-session` startet Kdenlive neu (Task 2, Smoke-Test beendet den Prozess und erwartet einen neuen).
3. **Kein Passwort gesetzt:** Offener Zugriff im Netz → `compose.yaml` verlangt `PASSWORD` (Task 3, Test: `docker compose config` ohne `.env` schlägt fehl).
4. **Fehlende Laufzeitbibliothek:** Kdenlive startet, aber ein MLT-Modul lädt nicht und Export scheitert → Prüfung aller gebauten ELF-Dateien mit `ldd` und echter Export per `melt` (Task 2).
5. **Fremde Besitzrechte auf `./media`:** Export schlägt fehl → `PUID`/`PGID` in Compose und README; Smoke-Test schreibt den Export als Benutzer `abc` nach `/media` (Task 2).

---

## Dateien

| Datei | Aufgabe |
|---|---|
| `Dockerfile` | Beide Stufen |
| `root/defaults/autostart` | Eine Zeile: `/usr/local/bin/kdenlive-session` |
| `root/usr/local/bin/kdenlive-session` | Startet Kdenlive, startet es nach Beenden neu |
| `compose.yaml`, `.env.example` | Betrieb |
| `tests/smoke.sh` | Prüft ein gebautes Image ohne Browser |
| `tests/browser.mjs` | Öffnet die Oberfläche im Browser, Screenshot |
| `.github/workflows/build.yml` | Baut Image, fährt `tests/smoke.sh` |
| `README.md` | Deutsche Anleitung |
| `.gitignore`, `.dockerignore` | `config/`, `media/`, `.env` ausschließen |

### Task 1: Build-Stufe

**Files:** Create `Dockerfile` (Stufe `build`), `.dockerignore`

**Interfaces — Produces:**
- Build-Parameter `KDENLIVE_SOURCE` (Standard `https://invent.kde.org/multimedia/kdenlive.git#v26.12.0`) und `MLT_SOURCE` (Standard `https://github.com/mltframework/mlt.git#v7.42.0`), jeweils per `ADD` geholt.
- `/out/` – Installationsbaum mit Präfix `/usr` (`/out/usr/bin/kdenlive`, `/out/usr/bin/melt`).
- `/out-meta/runtime-packages.txt` – ein Ubuntu-Paketname pro Zeile, abgeleitet per `ldd` + `dpkg -S` über alle ELF-Dateien in `/out`.

- [ ] Test zuerst: `docker build --target build -t kbe-build .` schlägt fehl (kein Dockerfile).
- [ ] Stufe `build` schreiben: Build-Abhängigkeiten über `apt-get build-dep kdenlive mlt` plus was CMake zusätzlich verlangt; MLT bauen und nach `/usr` **und** `/out` installieren; Kdenlive mit `-DBUILD_TESTING=OFF -DRELEASE_BUILD=ON -DCMAKE_BUILD_TYPE=Release` bauen, `DESTDIR=/out`.
- [ ] Prüfen: `docker run --rm kbe-build sh -c 'test -x /out/usr/bin/kdenlive && /usr/bin/melt --version | head -1 && wc -l /out-meta/runtime-packages.txt'` → `melt 7.42.0`, Paketliste nicht leer, enthält weder `libmlt` noch `melt`.
- [ ] Commit.

### Task 2: Laufzeit-Stufe, Start und Smoke-Test

**Files:** Modify `Dockerfile`; Create `root/defaults/autostart`, `root/usr/local/bin/kdenlive-session`, `tests/smoke.sh`

**Interfaces:**
- Consumes: `/out/`, `/out-meta/runtime-packages.txt` aus Task 1.
- Produces: Image-Tag `kdenlive-browser:local`; `tests/smoke.sh <image>` mit Exit-Code 0 bei Erfolg.

- [ ] `tests/smoke.sh` schreiben. Es startet den Container mit `PASSWORD=smoke`, frischem `/config` und `/media` und prüft:
  - `kdenlive --version` enthält `26.12.0`; `melt --version` enthält `7.42.0`.
  - Keine Zeile `not found` in `ldd` über `/usr/bin/kdenlive`, `/usr/bin/melt`, `/usr/lib/*/mlt-7/*.so`.
  - Export: `melt` rendert 2 s Testbild + Ton nach `/media/smoke.mp4` als Benutzer `abc`; `ffprobe` meldet einen `h264`- und einen `aac`-Stream.
  - `curl` auf Port 3000 ohne Zugangsdaten → 401, mit `abc:smoke` → 200.
  - Ein Prozess `kdenlive` läuft innerhalb von 120 s; ein Fenster mit Titel `Kdenlive` existiert (`xdotool`/`wmctrl`/`xprop` – was das Image hat).
  - Nach `pkill kdenlive` läuft binnen 30 s wieder einer (Review Focus 2).
  - Container-Neustart mit demselben `/config` → Kdenlive läuft wieder (Review Focus 1).
- [ ] Lauf gegen nicht existierendes Image schlägt fehl.
- [ ] Laufzeit-Stufe schreiben: Pakete aus `runtime-packages.txt` plus explizite Liste für QML-Module, Qt-/KDE-Plugins, Symbole, Effekte (`frei0r-plugins`, LADSPA), `ffmpeg`, `mediainfo`; `COPY --from=build /out/ /`; `COPY root/ /`; `ldconfig`; `ENV TITLE=Kdenlive`; `VOLUME /config /media`.
- [ ] `kdenlive-session`: Schleife, die `kdenlive` startet und nach Beenden nach 2 s neu startet; eigene D-Bus-Sitzung, falls keine vorhanden.
- [ ] `tests/smoke.sh kdenlive-browser:local` → Exit 0.
- [ ] Commit.

### Task 3: Betrieb, Browser-Nachweis, README

**Files:** Create `compose.yaml`, `.env.example`, `.gitignore`, `tests/browser.mjs`; Modify `README.md`

- [ ] `compose.yaml`: `build: .`, `image: kdenlive-browser:local`, Ports `3000:3000`, `3001:3001`, `PUID`, `PGID`, `TZ`, `CUSTOM_USER`, `PASSWORD: ${PASSWORD:?…}`, `shm_size: 1gb`, Volumes `./config:/config`, `./media:/media`, `restart: unless-stopped`. GPU-Block auskommentiert.
- [ ] Test: `docker compose config` ohne `.env` → Fehler mit Hinweis auf `PASSWORD`; mit `.env` → Exit 0.
- [ ] `tests/browser.mjs <url> <user> <password> <screenshot.png>`: öffnet die Seite mit HTTP-Auth, wartet auf das Videobild, speichert Screenshot; Exit ≠ 0, wenn das Bild einfarbig ist.
- [ ] End-to-End von Hand im Browser: Clip importieren, schneiden, exportieren, Datei mit `ffprobe` prüfen. Ergebnis und Screenshot in der README festhalten (`docs/screenshot.png`).
- [ ] README (Deutsch): Schnellstart, Ordner, Version ändern, GPU, Sicherheitshinweis, Grenzen, wie getestet.
- [ ] Commit.

### Task 4: CI

**Files:** Create `.github/workflows/build.yml`

- [ ] Workflow: bei Push und Pull Request `docker buildx build --load` mit GitHub-Actions-Cache, danach `tests/smoke.sh`. Kein Push in eine Registry.
- [ ] Prüfen: `actionlint` bzw. YAML-Parse lokal; Lauf auf GitHub nach dem Push beobachten.
- [ ] Commit.
