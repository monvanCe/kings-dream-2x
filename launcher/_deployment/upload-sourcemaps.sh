#!/bin/sh
# ---------------------------------------------------------------------------
# upload-sourcemaps.sh — launcher'in source map'lerini GlitchTip'e yukler.
#
#   sh _deployment/upload-sourcemaps.sh <release> -- <ana build'in docker build argumanlari>
#   orn: sh _deployment/upload-sourcemaps.sh wrapper@0.3.0 -- \
#          --build-arg VITE_BASE=/play/ --build-arg NPM_REGISTRY=... \
#          --build-arg APP_VERSION=0.3.0 -f _deployment/Dockerfile
#
# Map'ler FINAL IMAJA HIC GIRMEZ. Dockerfile'in builder asamasi debug id'yi
# yazip map'leri /app/sourcemaps'e ayirir; "sourcemaps" asamasi sadece onlari
# tasir. Bu script o asamayi --output ile host'a cikarir (ayni argumanlarla
# calistigi icin docker cache'inden gelir, yeniden derlenmez), sonra
# nginx_webnet'teki bir container'dan GlitchTip'e yukler ve klasoru siler.
#
# Gerekli: SENTRY_AUTH_TOKEN, SENTRY_ORG, SENTRY_PROJECT
# Opsiyonel: SENTRY_URL (varsayilan http://glitchtip:8000),
#            SENTRY_DOCKER_NETWORK (varsayilan nginx_webnet)
#
# BILEREK HIC HATA VERMEZ: GlitchTip yuzunden deploy durmasin.
# ---------------------------------------------------------------------------
set -u
RELEASE="${1:?release}"; shift
[ "${1:-}" = "--" ] && shift
SENTRY_CLI_VERSION="2.58.6"
OUT=".sourcemaps"

if [ -z "${SENTRY_AUTH_TOKEN:-}" ] || [ -z "${SENTRY_ORG:-}" ] || [ -z "${SENTRY_PROJECT:-}" ]; then
  echo "[sourcemaps] ⚠️  SENTRY_AUTH_TOKEN / SENTRY_ORG / SENTRY_PROJECT eksik -> yukleme atlandi"
  exit 0
fi

rm -rf "$OUT"
if ! DOCKER_BUILDKIT=1 docker build --target sourcemaps --output "type=local,dest=$OUT" "$@" . >/dev/null; then
  echo "[sourcemaps] ⚠️  map'ler cikarilamadi (docker --output / BuildKit?) -> yukleme atlandi"
  rm -rf "$OUT"; exit 0
fi
if ! find "$OUT" -name '*.map' | grep -q .; then
  echo "[sourcemaps] $OUT icinde .map yok -> atlandi"
  rm -rf "$OUT"; exit 0
fi

echo "[sourcemaps] $RELEASE -> ${SENTRY_URL:-http://glitchtip:8000} ($(find "$OUT" -name '*.map' | wc -l) map)"
if tar -C "$OUT" -cf - . | docker run --rm -i \
    --network "${SENTRY_DOCKER_NETWORK:-nginx_webnet}" \
    -e SENTRY_AUTH_TOKEN -e SENTRY_ORG -e SENTRY_PROJECT \
    -e SENTRY_URL="${SENTRY_URL:-http://glitchtip:8000}" \
    -e SENTRY_LOG_LEVEL="${SENTRY_LOG_LEVEL:-warn}" \
    -e NPM_CONFIG_REGISTRY="http://verdaccio:4873" \
    -e RELEASE="$RELEASE" -e CLI_VERSION="$SENTRY_CLI_VERSION" \
    node:22-alpine \
    sh -c 'set -e; mkdir -p /sm; tar -C /sm -xf -
           npx --yes "@sentry/cli@${CLI_VERSION}" sourcemaps upload --release "$RELEASE" /sm'; then
  echo "[sourcemaps] ✅ yuklendi"
else
  echo "[sourcemaps] ⚠️  yukleme BASARISIZ -> deploy devam ediyor, stack trace'ler minify gorunecek"
fi
rm -rf "$OUT"
exit 0
