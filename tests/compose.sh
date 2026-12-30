#!/usr/bin/env bash
# Prüft compose.yaml ohne einen Container zu starten.
#
#   tests/compose.sh
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
failures=0
pass() { echo "ok    $1"; }
fail() { echo "FAIL  $1"; failures=$((failures + 1)); }

# Eine vorhandene .env soll das Ergebnis nicht beeinflussen.
compose() { docker compose --env-file /dev/null "$@"; }

if compose config >/dev/null 2>&1; then fail "ohne PASSWORD startet nichts"; else pass "ohne PASSWORD startet nichts"; fi
if PASSWORD= compose config >/dev/null 2>&1; then fail "leeres PASSWORD wird abgelehnt"; else pass "leeres PASSWORD wird abgelehnt"; fi

config=$(PASSWORD=x compose config --format json 2>/dev/null)
http_ip=$(jq -r '.services.kdenlive.ports[] | select(.target == 3000) | .host_ip // "alle"' <<<"$config")
https_ip=$(jq -r '.services.kdenlive.ports[] | select(.target == 3001) | .host_ip // "alle"' <<<"$config")
# Über HTTP ginge das Passwort im Klartext durchs Netz.
[ "$http_ip" = 127.0.0.1 ] && pass "HTTP (3000) nur auf localhost" || fail "HTTP (3000) nur auf localhost (ist: $http_ip)"
[ "$https_ip" = alle ] && pass "HTTPS (3001) im Netz erreichbar" || fail "HTTPS (3001) im Netz erreichbar (ist: $https_ip)"

[ "$failures" -eq 0 ] || exit 1
