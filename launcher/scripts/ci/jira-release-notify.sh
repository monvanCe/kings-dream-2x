#!/bin/sh
# TEK UYGULAMALI repolar icin surum bazli Jira bildirimi (stage / production).
#
# slotclient-monorepo'da ticket listesi OYUN BASINA hesaplaniyor (game-tickets.txt
# / promote-tickets.txt) cunku orada tek pipeline'da 40 ayri paket release
# ediliyor. Burada tek bir uygulama var, dolayisiyla tek aralik + tek mesaj
# yeterli; ara dosyaya da gerek yok.
#
# Kullanim:
#   sh scripts/ci/jira-release-notify.sh stage      v0.3.0
#   sh scripts/ci/jira-release-notify.sh production 0.3.0     # "v" opsiyonel
#
# Aralik = <bir onceki v<semver> tag> .. <verilen tag>
#   Onceki tag, VERILEN TAG'DEN ULASILABILIR olanlar arasindan secilir
#   (`git tag --merged`). "En buyuk surum" degil: main/stage'de ileride duran
#   bir tag varsa (orn. hotfix) onu taban almak araligi ters cevirir.
#
# Ilk release'de (onceki tag yok) HICBIR SEY GONDERILMEZ: aksi halde reponun
# tum gecmisindeki ticket'lar tek mesajda Jira'ya dusuyor. slotclient'taki
# jira:prestage de ayni kurali uyguluyor.
#
# Ortam:
#   JIRA_COMPONENT  -> Jira bilesen adi. Verilmezse package.json "name".
#   DRY_RUN=1       -> istek atilmaz, payload yazdirilir.
set -eu

# SESSIZ OLUMU ENGELLE: set -eu altinda bir guard patlayinca script hicbir sey
# yazmadan cikabiliyor ve job'da yalnizca "exit code 1" goruluyor.
_jr_step="baslangic"
trap '_rc=$?; [ "$_rc" -eq 0 ] || echo "[jira-release-notify] HATA: \"${_jr_step}\" adiminda cikis=${_rc}" >&2' EXIT

ENVIRONMENT="${1:?kullanim: jira-release-notify.sh <stage|production> <tag>}"
RAW_TAG="${2:?kullanim: jira-release-notify.sh <stage|production> <tag>}"

case "$ENVIRONMENT" in
  stage|production) ;;
  *) echo "HATA: bu script yalnizca stage|production icin (verilen: ${ENVIRONMENT})." >&2; exit 1 ;;
esac

case "$RAW_TAG" in
  v*) TAG="$RAW_TAG" ;;
  *)  TAG="v${RAW_TAG}" ;;
esac
VERSION="${TAG#v}"

_jr_step="tag fetch"
# --force SART: sunucuda yer degistiren tag'ler var (prestage-last-success).
# Burada hata olumcul degil (tag lokalde de olabilir), ama sessiz de kalmasin.
if ! git fetch origin 'refs/tags/*:refs/tags/*' --force --quiet 2>/tmp/jr-fetch.err; then
  echo "⚠️  tag fetch basarisiz; lokal tag'lerle devam ediliyor." >&2
  # `[ -s f ] && sed ...` YAZMA: dosya bossa liste 1 doner; bu repodaki
  # tag_versions.sh ayni kalipta sessizce olmustu. Acik if kullaniliyor.
  if [ -s /tmp/jr-fetch.err ]; then
    sed -E 's#://[^@/]*@#://***@#g' /tmp/jr-fetch.err | sed 's/^/    git: /' >&2
  fi
fi
rm -f /tmp/jr-fetch.err

_jr_step="tag dogrulama (${TAG})"
if ! git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null 2>&1; then
  echo "❌ ${TAG} tagi bulunamadi. Tag atan job calismamis olabilir." >&2
  exit 1
fi

_jr_step="taban secimi"
# TABAN = <env>-last-success isaretcisi; yoksa bir onceki v<semver> tag.
#
# NEDEN ISARETCI: "bir onceki tag", production'in HER stage release'inden
# sonra promote edildigini VARSAYAR. Edilmezse aradaki release'lerin
# ticketlari sessizce duser (slotclient'ta olculdu: 3,5 haftalik pencerede
# 24 ticketin yalnizca 4'u bildiriliyordu). Isaretci, bildirim BASARIYLA
# gittikten sonra markers:<env> job'u tarafindan ileri tasiniyor; bildirim
# patlarsa yerinde kalir ve ticketlar bir sonraki turda yine raporlanir.
case "$ENVIRONMENT" in
  production) MARKER_ENV="prod" ;;
  *)          MARKER_ENV="$ENVIRONMENT" ;;
esac
MARKER="${MARKER_ENV}-last-success"

if git rev-parse -q --verify "refs/tags/${MARKER}^{commit}" >/dev/null 2>&1; then
  PREV_TAG="refs/tags/${MARKER}"
  echo "taban isaretci: ${MARKER}"
else
  # TAM ESLESME SART: capa olmadan "v1.2.3.4" gibi bozuk bir tag de gecer ve
  # surum siralamasinda dogru tag'in ustune cikip araligi bozar.
  PREV_TAG="$(git tag -l 'v[0-9]*' --merged "refs/tags/${TAG}" --sort=-v:refname 2>/dev/null \
    | grep -xE 'v[0-9]+\.[0-9]+\.[0-9]+([-+].*)?' \
    | grep -vxF "$TAG" \
    | head -n1 || true)"
  echo "${MARKER} isaretcisi yok; taban onceki tag: ${PREV_TAG:-(yok)}"
fi

if [ -z "$PREV_TAG" ]; then
  echo "ℹ️  ${TAG} oncesinde tag yok (ilk release); bildirim atlaniyor."
  exit 0
fi

RANGE="${PREV_TAG}..${TAG}"

_jr_step="bilesen adi"
COMPONENT="${JIRA_COMPONENT:-}"
if [ -z "$COMPONENT" ]; then
  # node'a bagimli DEGIL: shell runner'da node olmayabilir.
  COMPONENT="$(sed -nE 's/.*"name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' package.json | head -n1)"
fi
[ -n "$COMPONENT" ] || { echo "❌ bilesen adi bulunamadi (JIRA_COMPONENT ya da package.json name)." >&2; exit 1; }

_jr_step="ticket cikarma (${RANGE})"
# shellcheck source=scripts/ci/lib-tickets.sh
. ./scripts/ci/lib-tickets.sh

# Aralik LOG'A YAZILIR: bu tur job'lar daha once ciktisiz exit 1 verdi ve
# nerede oldugu anlasilamadi. Sessiz basarisizlik en pahali hata turu.
echo "aralik: ${RANGE} | bilesen: ${COMPONENT} | surum: ${VERSION}"
TICKETS="$(tickets_in_range "$RANGE")"
echo "bulunan ticketlar: ${TICKETS:-(yok)}"

_jr_step="jira-notify (${ENVIRONMENT})"
sh scripts/ci/jira-notify.sh "$ENVIRONMENT" "$TICKETS" "$COMPONENT" "$VERSION"
