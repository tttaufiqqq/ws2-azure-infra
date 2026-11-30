#!/bin/bash
# Runs the Animal Shelter app's own test suite against THROWAWAY databases in Docker.
#
#   wsl.exe -e bash scripts/app-tests/run.sh [extra arguments for `php artisan test`]
#
# Why not just run it? The app's tests write to five real databases (docs/08-testing.md in the app
# repo), and what they connect to is decided by .env.testing, which on a developer machine can
# point at the real ones. So this script:
#   - copies ONLY files git tracks (or would track) into a temp folder: .env and .env.testing are
#     git-ignored, so they are never copied;
#   - starts PostgreSQL, MySQL and MariaDB containers on a private Docker network;
#   - passes the five connections as real environment variables, which win over any .env file;
#   - refuses to run unless every configured host is one of those containers.
#
# Output goes to $OUT (default: scripts/app-tests/last-run.txt next to this script).
set -uo pipefail

APP="${APP_REPO:-/mnt/c/Users/taufi/Documents/Dev/Animal-Shelter-Workshop}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${OUT:-$HERE/last-run.txt}"
SRC="$(mktemp -d /tmp/shelter-src.XXXXXX)"
NET="shelter-tests-net"
PW="throwaway-pw-1"
PREFIX="shelter-t"

cleanup() {
  docker rm -f ${PREFIX}-pg ${PREFIX}-my ${PREFIX}-md >/dev/null 2>&1
  docker network rm "$NET" >/dev/null 2>&1
  rm -rf "$SRC"
}
trap cleanup EXIT

echo "== copying tracked source (no .env files)"
( cd "$APP" && git ls-files -co --exclude-standard -z | tar --null -T - -cf - ) | tar -xf - -C "$SRC"
if ls "$SRC"/.env "$SRC"/.env.testing >/dev/null 2>&1; then echo "REFUSING: an .env file was copied"; exit 3; fi
cp "$HERE/Dockerfile" "$SRC/Dockerfile.tests"
echo "   $(find "$SRC" -type f | wc -l) files"

echo "== starting throwaway databases"
docker rm -f ${PREFIX}-pg ${PREFIX}-my ${PREFIX}-md >/dev/null 2>&1
docker network create "$NET" >/dev/null
docker run -d --name ${PREFIX}-pg --network "$NET" -e POSTGRES_PASSWORD="$PW" -e POSTGRES_DB=users_test postgres:16-alpine >/dev/null
docker run -d --name ${PREFIX}-my --network "$NET" -e MYSQL_ROOT_PASSWORD="$PW" mysql:8.0 >/dev/null
docker run -d --name ${PREFIX}-md --network "$NET" -e MARIADB_ROOT_PASSWORD="$PW" mariadb:10.11 >/dev/null

wait_for() { # name, command...
  local n="$1"; shift
  for i in $(seq 1 60); do "$@" >/dev/null 2>&1 && { echo "   $n ready"; return 0; }; sleep 2; done
  echo "   $n NOT ready"; return 1
}
wait_for postgres docker exec ${PREFIX}-pg pg_isready -U postgres || exit 4
wait_for mysql    docker exec ${PREFIX}-my mysqladmin ping -uroot -p"$PW" --silent || exit 4
wait_for mariadb  docker exec ${PREFIX}-md mariadb-admin ping -uroot -p"$PW" --silent || exit 4
sleep 5   # the first-run initialisation restarts mysql once
wait_for mysql    docker exec ${PREFIX}-my mysqladmin ping -uroot -p"$PW" --silent || exit 4

docker exec ${PREFIX}-my mysql -uroot -p"$PW" -e "CREATE DATABASE shelter_test; CREATE DATABASE animals_test;" 2>/dev/null
docker exec ${PREFIX}-md mariadb -uroot -p"$PW" -e "CREATE DATABASE reporting_test; CREATE DATABASE booking_test;" 2>/dev/null

echo "== building the test image (first time: several minutes)"
docker build -f "$SRC/Dockerfile.tests" -t shelter-tests "$SRC" >/tmp/shelter-build.log 2>&1 || { tail -30 /tmp/shelter-build.log; echo "image build failed"; exit 5; }

# the five connections, as real environment variables (they override any .env file)
ENVS=(
  -e APP_ENV=testing -e APP_DEBUG=true
  -e DB1_HOST=${PREFIX}-md -e DB1_PORT=3306 -e DB1_DATABASE=reporting_test -e DB1_USERNAME=root -e DB1_PASSWORD="$PW"
  -e DB2_HOST=${PREFIX}-my -e DB2_PORT=3306 -e DB2_DATABASE=shelter_test   -e DB2_USERNAME=root -e DB2_PASSWORD="$PW"
  -e DB3_HOST=${PREFIX}-my -e DB3_PORT=3306 -e DB3_DATABASE=animals_test   -e DB3_USERNAME=root -e DB3_PASSWORD="$PW"
  -e DB4_HOST=${PREFIX}-md -e DB4_PORT=3306 -e DB4_DATABASE=booking_test   -e DB4_USERNAME=root -e DB4_PASSWORD="$PW"
  -e DB5_HOST=${PREFIX}-pg -e DB5_PORT=5432 -e DB5_DATABASE=users_test     -e DB5_USERNAME=postgres -e DB5_PASSWORD="$PW"
  -e DB_CONNECTION=users
)
IMAGE=shelter-tests
if [ "${BROWSER:-0}" = "1" ]; then
  echo "== building the browser image (Node, Chromium, front-end build; first time: several minutes)"
  cp "$HERE/Dockerfile.browser" "$SRC/Dockerfile.browser"
  docker build -f "$SRC/Dockerfile.browser" -t shelter-tests-browser "$SRC" >/tmp/shelter-build-browser.log 2>&1 || { tail -30 /tmp/shelter-build-browser.log; echo "browser image build failed"; exit 5; }
  IMAGE=shelter-tests-browser
fi
# A test run that hangs (one browser test did, for 41 minutes) must not hang the caller. A background
# watchdog removes the container after TEST_TIMEOUT seconds; `timeout docker run` did not stop it.
run() {
  ( exec >/dev/null 2>&1; sleep "${TEST_TIMEOUT:-900}"; docker rm -f shelter-t-run ) &   # no stdout: a pipe to tail would wait for it
  local wd=$!
  docker run --rm --name shelter-t-run --network "$NET" "${ENVS[@]}" "$IMAGE" "$@" </dev/null
  local rc=$?
  pkill -P "$wd" 2>/dev/null; kill "$wd" 2>/dev/null
  return $rc
}
echo "== safety check: every database host must be one of the throwaway containers"
KEY=$(run php artisan key:generate --show 2>/dev/null | tail -1)
ENVS+=(-e APP_KEY="$KEY")
HOSTS=$(run php -r 'require "vendor/autoload.php"; $app=require "bootstrap/app.php"; $app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap(); foreach (["reporting","shelter","animals","booking","users"] as $c) echo config("database.connections.$c.host"), " ";' 2>&1)
echo "   configured hosts: $HOSTS"
for h in $HOSTS; do case "$h" in ${PREFIX}-pg|${PREFIX}-my|${PREFIX}-md) ;; *) echo "REFUSING: $h is not a throwaway database"; exit 6;; esac; done

{
  echo "# app test run, $(date -u +%Y-%m-%dT%H:%M:%SZ), throwaway databases: postgres:16, mysql:8.0, mariadb:10.11"
  echo "== migrating the five throwaway databases"
  run php artisan db:fresh-all --force 2>&1 | tail -15
  echo "== running the suite: php artisan test $*"
  # PRE_CMD (optional) runs inside the container first, e.g. to patch a test while checking a hypothesis
  run bash -c "${PRE_CMD:-true}; php artisan test ${PEST_FLAGS---compact} $*" 2>&1
} | tee "$OUT"
echo "== output saved to $OUT"
