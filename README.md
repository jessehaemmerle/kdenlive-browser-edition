# Kdenlive Browser Edition

Der Videoeditor [Kdenlive](https://kdenlive.org), aus dem KDE-Quellcode gebaut,
in einem Docker-Container – bedient im Browser-Tab, mit Bild und Ton.

![Kdenlive im Browser](docs/screenshot.png)

Kdenlive läuft dabei auf dem Rechner mit dem Container (Server, NAS, starker
PC). Der Browser zeigt nur den gestreamten Bildschirm und schickt Maus und
Tastatur zurück. Geschnitten und gerechnet wird also auf dem Server, nicht auf
dem Gerät, vor dem man sitzt.

## Schnellstart

Voraussetzung: Docker mit Compose.

```bash
git clone https://github.com/jessehaemmerle/kdenlive-browser-edition.git
cd kdenlive-browser-edition
cp .env.example .env
```

In `.env` ein `PASSWORD` eintragen (ohne startet der Container nicht) und bei
Bedarf `PUID`/`PGID` auf die eigenen Werte aus `id` setzen. Dann:

```bash
docker compose up -d --build
```

Der erste Build kompiliert MLT und Kdenlive vollständig. Auf vier Kernen dauert
das rund 15 Minuten, auf schwächeren Geräten entsprechend länger. Das Image wird
etwa 3,3 GB groß.

Danach im Browser öffnen:

| Von wo | Adresse |
|---|---|
| Derselbe Rechner | `https://localhost:3001` oder `http://localhost:3000` |
| Anderes Gerät im Netz | `https://<server>:3001` |

Der HTTP-Port ist nur vom Rechner selbst erreichbar, damit das Passwort nie
unverschlüsselt durchs Netz geht; außerdem sperren Browser die nötige
Videotechnik ohne HTTPS. Das Zertifikat ist selbst signiert; die Warnung des
Browsers muss einmal bestätigt werden. Anmeldung mit `CUSTOM_USER` und
`PASSWORD` aus der `.env`.

## Ordner

| Ordner auf dem Host | Im Container | Inhalt |
|---|---|---|
| `./media` | `/media` | Videos und Exporte. In Kdenlive der Ort „Videos“; Datei-Dialoge und der Render-Dialog beginnen dort. |
| `./config` | `/config` | Einstellungen, Zwischenspeicher, das HTTPS-Zertifikat. |

Beide Ordner überleben Neustarts und neue Image-Versionen. Projektdateien am
besten ebenfalls unter `/media` speichern.

Dateien lassen sich auch über die Seitenleiste der Weboberfläche hoch- und
herunterladen (schmaler Griff am linken Rand).

## Einstellungen (`.env`)

| Variable | Bedeutung | Standard |
|---|---|---|
| `CUSTOM_USER`, `PASSWORD` | Anmeldung im Browser | `kdenlive`, – |
| `PUID`, `PGID` | Besitzer der Dateien in `./config` und `./media` | `1000` |
| `TZ` | Zeitzone | `Europe/Vienna` |
| `LC_ALL` | Sprache der Oberfläche, z. B. `en_US.UTF-8` | `de_DE.UTF-8` |
| `HTTP_PORT`, `HTTPS_PORT` | Ports auf dem Host | `3000`, `3001` |
| `KDENLIVE_REF`, `MLT_REF` | Zu bauende Version: Tag, Branch oder Commit | `v26.12.0`, `v7.42.0` |

### Andere Kdenlive-Version bauen

`KDENLIVE_REF` in `.env` ändern, zum Beispiel auf `master` oder einen anderen
Tag, dann neu bauen:

```bash
docker compose build --no-cache && docker compose up -d
```

`--no-cache` ist bei Branches nötig, weil Docker sonst den zuletzt geholten
Stand wiederverwendet. Verlangt die gewählte Kdenlive-Version ein neueres MLT,
bricht der Build mit einer entsprechenden CMake-Meldung ab; dann `MLT_REF`
anheben. Kdenlive kommt von `invent.kde.org`, MLT von
`github.com/mltframework/mlt`; andere Repositories lassen sich über die
Build-Parameter `KDENLIVE_REPO` und `MLT_REPO` setzen.

## Gut zu wissen

- **Fehlersuche:** `docker compose logs kdenlive` zeigt auch die Ausgaben von
  Kdenlive selbst.
- **Kdenlive geschlossen?** Es startet nach zwei Sekunden neu. Nicht
  gespeicherte Arbeit bietet Kdenlive beim nächsten Start zur Wiederherstellung
  an.
- **Sehr kleine Oberfläche auf hochauflösenden Bildschirmen (Retina, 4K):**
  Kdenlive startet, bevor sich der Browser verbindet, und kennt dessen
  Skalierung noch nicht. Kdenlive einmal über das X oben rechts schließen; nach
  dem automatischen Neustart stimmt die Größe.
- **Grafikkarte:** Standardmäßig wird auf der CPU gerechnet, das läuft überall.
  Für Intel/AMD lässt sich die Grafikkarte durchreichen, indem in `compose.yaml`
  der Block `devices: - /dev/dri:/dev/dri` einkommentiert wird. Das ist hier
  nicht getestet, weil die Testumgebung keine Grafikkarte hat.
- **Nicht enthalten:** der Rauschfilter RNNoise (in Ubuntu 26.04 nicht als Paket
  verfügbar) und Sprachmodelle für die automatische Untertitelung (Größe).

## Sicherheit

Gedacht ist der Betrieb für eine Person im Heimnetz, hinter einem VPN oder
einem Reverse-Proxy mit eigenem TLS – nicht direkt am offenen Internet.

- Der einzige Schutz ist Benutzername und Passwort (HTTP Basic Auth).
- Von Docker veröffentlichte Ports umgehen Firewalls wie `ufw`. Port 3001 ist
  damit in jedem Netz erreichbar, an dem der Rechner hängt.
- Wer angemeldet ist, kann im Container Programme starten und hat dort
  Root-Rechte (`sudo` ohne Passwort) sowie vollen Zugriff auf `./media` und
  `./config`. Das Basisimage kennt Schalter, um das einzuschränken
  (`HARDEN_DESKTOP=true`, `DISABLE_SUDO=true`).

## Wie es gebaut ist

Das `Dockerfile` hat zwei Stufen:

1. **`build`** (Ubuntu 26.04) holt MLT und Kdenlive per Git, kompiliert beide
   und ermittelt aus den fertigen Programmen, welche Ubuntu-Pakete sie zur
   Laufzeit brauchen. MLT wird mitgebaut, weil Ubuntu 26.04 nur Version 7.36
   liefert, Kdenlive 26.12 aber mindestens 7.42 verlangt.
2. **Laufzeit** nimmt das Basisimage
   [`lsiobase/selkies`](https://github.com/linuxserver/docker-baseimage-selkies)
   (Ubuntu 26.04), installiert die ermittelten Pakete und kopiert das
   Build-Ergebnis hinein. [Selkies](https://github.com/selkies-project/selkies)
   streamt Bildschirm und Ton in den Browser. `kdenlive-session` startet
   Kdenlive und startet es neu, wenn es beendet wird.

## Tests

```bash
tests/smoke.sh kdenlive-browser:local
```

Der Smoke-Test startet das Image und prüft ohne Browser: Versionen von Kdenlive
und MLT, keine fehlenden Bibliotheken, Export per `melt` nach `/media` mit
H.264 und AAC, Weboberfläche nur mit Passwort erreichbar, Kdenlive läuft, kommt
nach dem Beenden wieder und übersteht einen Container-Neustart. GitHub Actions
baut bei Änderungen am Image und fährt diesen Test. `tests/compose.sh` prüft
die Compose-Datei, ohne einen Container zu starten.

```bash
NODE_PATH="$(npm root -g)" node tests/browser.mjs http://localhost:3000/ kdenlive '<passwort>' screenshot.png
```

Der Browser-Test (braucht Playwright) öffnet die Oberfläche wie ein Nutzer,
wartet auf das gestreamte Bild und speichert einen Screenshot.

## Lizenz und Herkunft

Die Dateien in diesem Repository stehen unter der GPL-3.0 (siehe `LICENSE`).
Kdenlive (GPL-3.0-or-later) und MLT (LGPL/GPL) gehören ihren jeweiligen
Projekten; dieses Repository enthält deren Quellcode nicht, sondern baut ihn
beim Erstellen des Images.
