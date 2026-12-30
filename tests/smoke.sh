#!/usr/bin/env bash
# Smoke-Test für ein gebautes Image: startet den Container und prüft ohne
# Browser, dass Kdenlive läuft, exportieren kann und die Weboberfläche
# nur mit Passwort erreichbar ist.
#
#   tests/smoke.sh <image>
set -uo pipefail

image=${1:?usage: tests/smoke.sh <image>}
name="kdenlive-smoke-$$"
config_vol="$name-config"
media_vol="$name-media"
failures=0

cleanup() {
    docker rm -f "$name" >/dev/null 2>&1
    docker volume rm -f "$config_vol" "$media_vol" >/dev/null 2>&1
}
trap cleanup EXIT

pass() { echo "ok    $1"; }
fail() { echo "FAIL  $1"; [ -n "${2:-}" ] && echo "      $2"; failures=$((failures + 1)); }

# check <name> <command...>: passes when the command exits 0
check() {
    local label=$1 out
    shift
    if out=$("$@" 2>&1); then pass "$label"; else fail "$label" "$(tail -n 5 <<<"$out")"; fi
}

# wait_for <seconds> <command...>: retries until the command exits 0
wait_for() {
    local deadline=$((SECONDS + $1))
    shift
    until "$@" >/dev/null 2>&1; do
        [ "$SECONDS" -ge "$deadline" ] && return 1
        sleep 2
    done
}

in_container() { docker exec "$name" "$@"; }
# as the desktop user, with the environment the streamed session uses
as_user() {
    docker exec -u abc -e HOME=/config -e DISPLAY=:1 \
        -e XAUTHORITY=/config/.XDG/Xauthority -e XDG_RUNTIME_DIR=/config/.XDG "$name" "$@"
}
http_status() { curl -s -o /dev/null -m 5 -w '%{http_code}' "$@" "http://127.0.0.1:$port/"; }
kdenlive_pid() { in_container pgrep -x kdenlive | head -n 1; }
kdenlive_window() { as_user xdotool search --onlyvisible --class kdenlive; }

docker image inspect "$image" >/dev/null 2>&1 || { echo "FAIL  image $image does not exist"; exit 1; }

# Named volumes start out owned by root, like bind-mount folders that Docker
# creates itself. The image has to cope with that.
docker run -d --name "$name" --shm-size=1g -e PASSWORD=smoke \
    -p 127.0.0.1::3000 -p 127.0.0.1::3001 -v "$config_vol:/config" -v "$media_vol:/media" "$image" >/dev/null || exit 1
port=$(docker port "$name" 3000/tcp | head -n 1 | sed 's/.*://')
https_port=$(docker port "$name" 3001/tcp | head -n 1 | sed 's/.*://')

echo "== Weboberfläche"
check "antwortet innerhalb von 120 s" wait_for 120 sh -c "[ \"\$(curl -s -o /dev/null -m 5 -w '%{http_code}' http://127.0.0.1:$port/)\" != 000 ]"
status=$(http_status)
[ "$status" = 401 ] && pass "ohne Zugangsdaten: 401" || fail "ohne Zugangsdaten: 401" "war $status"
status=$(http_status -u abc:smoke)
[ "$status" = 200 ] && pass "mit Zugangsdaten: 200" || fail "mit Zugangsdaten: 200" "war $status"

status=$(curl -sk -o /dev/null -m 5 -w '%{http_code}' -u abc:smoke "https://127.0.0.1:$https_port/")
[ "$status" = 200 ] && pass "HTTPS mit Zugangsdaten: 200" || fail "HTTPS mit Zugangsdaten: 200" "war $status"

echo "== Aus dem Quellcode gebaut"
check "melt --version nennt ${MLT_VERSION:=7.42.0}" \
    sh -c "docker exec $name melt --version 2>&1 | grep -F '$MLT_VERSION'"
check "kein MLT/Kdenlive aus Ubuntu-Paketen" \
    sh -c "! docker exec $name dpkg-query -W -f '\${Package} \${db:Status-Abbrev}\n' | grep -E '^(kdenlive|melt|libmlt)[^ ]* ii'"
check "keine fehlenden Bibliotheken" \
    in_container sh -c 'ldd /usr/bin/kdenlive /usr/bin/kdenlive_render /usr/bin/melt /usr/lib/*/libmlt*.so.7 /usr/lib/*/mlt-7/*.so > /tmp/ldd.txt && ! grep "not found" /tmp/ldd.txt'

check "Projektdateien (.kdenlive) werden als solche erkannt" \
    in_container sh -c 'echo "<?xml version=\"1.0\"?><mlt/>" > /tmp/probe.kdenlive && gio info -a standard::content-type /tmp/probe.kdenlive | grep -F application/x-kdenlive'

echo "== Sitzung"
check "Kdenlive-Prozess läuft innerhalb von 120 s" wait_for 120 kdenlive_pid
check "Kdenlive-Fenster ist sichtbar" wait_for 60 kdenlive_window
check "Tonausgabe ist erreichbar" as_user pactl info
check "kdenlive --version nennt ${KDENLIVE_VERSION:=26.12.0}" \
    sh -c "$(declare -f as_user); name=$name; as_user kdenlive --version | grep -F '$KDENLIVE_VERSION'"

echo "== Export"
check "melt rendert Bild, Text und Ton nach /media" \
    as_user env QT_QPA_PLATFORM=offscreen melt -profile atsc_720p_25 \
        color:blue out=49 -attach qtext:Smoke -audio-track tone: out=49 \
        -consumer avformat:/media/smoke.mp4 vcodec=libx264 acodec=aac
streams=$(in_container ffprobe -v error -show_entries stream=codec_name -of csv=p=0 /media/smoke.mp4 2>&1 | sort | tr '\n' ' ')
[ "$streams" = "aac h264 " ] && pass "Export enthält h264 und aac" || fail "Export enthält h264 und aac" "ffprobe: $streams"

echo "== Robustheit"
old_pid=$(kdenlive_pid)
in_container pkill -x kdenlive
check "Kdenlive startet nach dem Beenden neu" \
    wait_for 60 sh -c "new=\$(docker exec $name pgrep -x kdenlive | head -n 1); [ -n \"\$new\" ] && [ \"\$new\" != '$old_pid' ]"
check "Neustart von Kdenlive steht im Container-Log" \
    sh -c "docker logs $name 2>&1 | grep -F '[kdenlive-session] Kdenlive beendet'"

# Ein Medienordner, der einem anderen Benutzer als root gehört, ist Absicht
# und darf beim Start nicht übernommen werden.
in_container chown 4242:4242 /media
docker restart "$name" >/dev/null
check "Kdenlive läuft nach Container-Neustart mit bestehendem /config" wait_for 120 kdenlive_pid
check "Fenster ist nach Neustart sichtbar" wait_for 60 kdenlive_window
owner=$(in_container stat -c %u /media)
[ "$owner" = 4242 ] && pass "fremder Besitzer von /media bleibt erhalten" || fail "fremder Besitzer von /media bleibt erhalten" "Besitzer ist jetzt $owner"
check "Hinweis auf PUID steht im Container-Log" \
    sh -c "docker logs $name 2>&1 | grep -F '[init-kdenlive-config]' | grep -F PUID"

echo
if [ "$failures" -gt 0 ]; then
    echo "$failures Prüfung(en) fehlgeschlagen. Container-Log (Ende):"
    docker logs "$name" 2>&1 | tail -n 40
    exit 1
fi
echo "Alle Prüfungen bestanden."
