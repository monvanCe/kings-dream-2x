#!/bin/sh
# Jira automation webhook'una deploy bildirimi gonderir.
#
# Kullanim:
#   sh scripts/ci/jira-notify.sh prestage   "SM-297" wrapper   latest
#   sh scripts/ci/jira-notify.sh stage      "SM-297" kings-dream 0.5.1
#   sh scripts/ci/jira-notify.sh production "SM-297" kings-dream 0.5.1
#
#   TOPLU (cok uygulamali release) - UC ORTAMIN HEPSINDE:
#   sh scripts/ci/jira-notify.sh prestage   --batch releases.txt
#   sh scripts/ci/jira-notify.sh stage      --batch releases.txt
#   sh scripts/ci/jira-notify.sh production --batch releases.txt
#
#     releases.txt satir bicimi:  slug|version|SM-1 SM-2
#     Ticket'i olmayan satirlar ATLANIR; hicbiri kalmazsa istek GITMEZ.
#
# PAYLOAD SEKLI UC ORTAMDA DA AYNI:
#   {"environment":"<env>","releases":[{"game":..,"version":..,"tickets":[..]}]}
# Ortama gore degisen tek sey webhook adresi ve token. Boylece Jira tarafinda
# ortam basina ayri kural yazmak gerekmiyor; tek sekil, tek ayristirma.
#
# NEDEN TOPLU MOD VAR:
#   Genis bir degisiklik (ortak paket, motor) 40 oyunu birden release
#   edebiliyor ve her biri icin ayri webhook atiliyordu. Iki sonucu vardi:
#   Jira automation kotasi doluyordu, ve yogunlukta bazi istekler basarisiz
#   olup o surumler hic raporlanmiyordu. Tek istek ikisini de cozer.
#
#   TAKAS: tek yanit geldigi icin oyun bazinda basari takibi yapilamaz.
#   Istek ya tumuyle basarili olur ya tumuyle basarisiz; basarisizlikta
#   hicbir isaretci ilerlemez ve butun ticketlar bir sonraki turda yeniden
#   raporlanir. Kismi duruma gore bu daha ongorulebilir.
#
# KURALLAR (Jira tarafiyla anlasilan sozlesme):
#   - Ticket listesi BOSSA HICBIR SEY GONDERILMEZ.
#   - version "v" ONEKI OLMADAN gonderilir (0.5.1, v0.5.1 degil).
#   - prestage'de SURUM NUMARASI YOK: o noktada henuz tag atilmamis ve
#     paket surumu bumplanmamis olabiliyor. Alani bos birakmak yerine
#     "latest" gonderiyoruz - alan her ortamda dolu, Jira tarafi "surum
#     bilinmiyor" diye ayri bir dal yazmak zorunda kalmiyor.
#   - game, Jira bilesen adiyla BIREBIR ayni olmali (slug).
#   - Yalnizca deploy BASARILI olduktan sonra cagrilmali (CI tarafinda `needs`).
#   - Jira 200 doner; baska her sey hata sayilir.
#
# Ortam degiskenleri (GitLab CI/CD, MASKED olarak tanimlanmali):
#   JIRA_WEBHOOK_TOKEN_PRESTAGE
#   JIRA_WEBHOOK_TOKEN_STAGE
#   JIRA_WEBHOOK_TOKEN_PRODUCTION
#
#   DRY_RUN=1  -> istek atmaz, gonderecegi payload'i yazdirir (token gerekmez)
set -eu

ENVIRONMENT="${1:?kullanim: jira-notify.sh <prestage|stage|production> <tickets> [game] [version]}"
TICKETS="${2-}"
GAME="${3-}"
VERSION="${4-}"

DRY_RUN="${DRY_RUN:-0}"

# Webhook adresleri ortam basina ayri; token'lari da ayri.
case "$ENVIRONMENT" in
  prestage)
    URL="https://api-private.atlassian.com/automation/webhooks/jira/a/a0136015-40db-40d4-9030-31b545f73f1b/01a1ef41-4329-7207-a324-c80354b53fb9"
    TOKEN="${JIRA_WEBHOOK_TOKEN_PRESTAGE-}"
    ;;
  stage)
    URL="https://api-private.atlassian.com/automation/webhooks/jira/a/a0136015-40db-40d4-9030-31b545f73f1b/01a1ef41-9643-7a09-82cd-acf357de729f"
    TOKEN="${JIRA_WEBHOOK_TOKEN_STAGE-}"
    ;;
  production)
    URL="https://api-private.atlassian.com/automation/webhooks/jira/a/a0136015-40db-40d4-9030-31b545f73f1b/01a1ef41-929f-7a4a-b708-ba40e38417e8"
    TOKEN="${JIRA_WEBHOOK_TOKEN_PRODUCTION-}"
    ;;
  *)
    echo "HATA: bilinmeyen ortam: ${ENVIRONMENT} (prestage|stage|production)" >&2
    exit 1
    ;;
esac

. ./scripts/ci/lib-tickets.sh

# JSON kacisi yapmiyoruz (slug ve semver guvenli karakterler). Beklenmedik
# bir karakter gelirse SESSIZCE bozuk JSON uretmek yerine DURUYORUZ.
assert_json_safe() {
  case "$1" in
    *'"'*|*'\'*|*' '*)
      echo "HATA: JSON'a guvenle konamayacak deger: '$1'" >&2
      exit 1 ;;
  esac
}

# ============================================================================
# TOPLU MOD
# ============================================================================
if [ "${2-}" = "--batch" ]; then
  BATCH_FILE="${3:?kullanim: jira-notify.sh <env> --batch <dosya>}"
  [ -f "$BATCH_FILE" ] || { echo "HATA: dosya yok: ${BATCH_FILE}" >&2; exit 1; }

  RELEASES=""
  COUNT=0
  SKIPPED=0
  # Yonlendirme ile okuma: POSIX sh'da dongu alt kabukta KOSMAZ, yani
  # COUNT ve RELEASES dongu bitince de gecerli kalir.
  while IFS='|' read -r B_SLUG B_VERSION B_TICKETS; do
    [ -n "${B_SLUG:-}" ] || continue
    # Spec: ticket yoksa o oyun icin hicbir sey gonderilmez.
    if [ -z "${B_TICKETS:-}" ]; then
      SKIPPED=$((SKIPPED + 1))
      continue
    fi
    # Surum bos gelebilir (prestage: tag/bump henuz yok). Bos string yerine
    # "latest" - alan her zaman dolu, Jira tarafi tek sekil goruyor.
    B_VERSION="${B_VERSION:-latest}"
    B_VERSION="${B_VERSION#v}"
    assert_json_safe "$B_SLUG"
    assert_json_safe "$B_VERSION"

    [ "$COUNT" = "0" ] || RELEASES="${RELEASES},"
    RELEASES="${RELEASES}$(printf '{"game":"%s","version":"%s","tickets":%s}' \
      "$B_SLUG" "$B_VERSION" "$(tickets_json "$B_TICKETS")")"
    COUNT=$((COUNT + 1))
  done < "$BATCH_FILE"

  if [ "$COUNT" = "0" ]; then
    echo "ℹ️  jira(${ENVIRONMENT}): ticket'i olan oyun yok (${SKIPPED} atlandi), gonderilmiyor."
    exit 0
  fi

  PAYLOAD="$(printf '{"environment":"%s","releases":[%s]}' "$ENVIRONMENT" "$RELEASES")"
  echo "→ jira(${ENVIRONMENT}) TOPLU: ${COUNT} oyun${SKIPPED:+, ${SKIPPED} ticketsiz atlandi}"

# ============================================================================
# TEKLI MOD (prestage + tek uygulamali projeler)
# ============================================================================
else
  # Spec: "If there are no ticket numbers, don't send anything."
  if [ -z "$TICKETS" ]; then
    echo "ℹ️  jira(${ENVIRONMENT}): ticket yok${GAME:+ (${GAME})}, gonderilmiyor."
    exit 0
  fi

  TICKETS_JSON="$(tickets_json "$TICKETS")"

  # game HER ORTAMDA zorunlu: prestage'de de hangi uygulamanin bildirildigi
  # belli olmali (monorepo'da oyun slug'i, tek uygulamali projelerde
  # JIRA_COMPONENT). Eskiden prestage'de bu alan hic yoktu ve Jira tarafinda
  # "hangi bilesen" sorusunun cevabi payload'da bulunmuyordu.
  : "${GAME:?game zorunlu (prestage dahil)}"
  # Surum bos gelebilir (prestage); bkz. basliktaki not.
  VERSION="${VERSION:-latest}"
  # Guvenlik agi: version'da "v" oneki kalmasin.
  VERSION="${VERSION#v}"
  assert_json_safe "$GAME"
  assert_json_safe "$VERSION"
  # Tek uygulama da olsa "releases" dizisi icinde - toplu modla ve diger
  # ortamlarla AYNI sekil, dolayisiyla Jira tarafinda tek kural yeter.
  PAYLOAD="$(printf '{"environment":"%s","releases":[{"game":"%s","version":"%s","tickets":%s}]}' \
    "$ENVIRONMENT" "$GAME" "$VERSION" "$TICKETS_JSON")"

  echo "→ jira(${ENVIRONMENT}) ${GAME}@${VERSION}: ${TICKETS_JSON}"
fi

# PAYLOAD HER ZAMAN LOG'A YAZILIR - yalnizca dry-run'da degil.
#
# Govdede gizli bir sey YOK: oyun slug'lari, surumler ve SM-### numaralari.
# Token GOVDEDE DEGIL, X-Automation-Webhook-Token basliginda; o asla
# yazdirilmiyor.
#
# Toplu modda 40 oyunun tamami tek bir istekte gidiyor; "ne gonderdik"
# sorusunun cevabi job log'unda olmazsa, Jira tarafinda eksik gorunen bir
# surumun bizden mi kaynaklandigini anlamanin yolu kalmiyor.
echo "   payload: ${PAYLOAD}"

if [ "$DRY_RUN" = "1" ]; then
  echo "   (dry-run) POST ${URL} -- istek GONDERILMEDI"
  exit 0
fi

: "${TOKEN:?HATA: ${ENVIRONMENT} icin webhook token tanimli degil (masked CI variable)}"

# --fail-with-body: HTTP hatasinda govdeyi de yazdirir, sessizce gecmez.
# Token ASLA log'a yazilmaz; -H degeri echo edilmiyor.
HTTP_CODE="$(curl -sS --fail-with-body --retry 3 --retry-connrefused \
  -o /tmp/jira-resp.txt -w '%{http_code}' \
  -X POST "$URL" \
  -H 'Content-Type: application/json' \
  -H "X-Automation-Webhook-Token: ${TOKEN}" \
  --data-raw "$PAYLOAD")" || {
    echo "❌ jira(${ENVIRONMENT}) istegi basarisiz." >&2
    sed 's/^/   /' /tmp/jira-resp.txt >&2 2>/dev/null || true
    rm -f /tmp/jira-resp.txt
    exit 1
  }

rm -f /tmp/jira-resp.txt

if [ "$HTTP_CODE" != "200" ]; then
  echo "❌ jira(${ENVIRONMENT}) beklenmeyen HTTP ${HTTP_CODE} (200 beklenir)." >&2
  exit 1
fi

echo "   ok (200)"
