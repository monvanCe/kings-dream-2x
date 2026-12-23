#!/bin/sh
# Jira bildirim TABANI isaretcilerini ileri tasir.
#
#   sh scripts/ci/advance-markers.sh <stage|prod> --list <dosya>
#   sh scripts/ci/advance-markers.sh <stage|prod> --tag  <tag>     # tek uygulama
#
# --list dosyasinin satir formati:  slug|version[|...]
#   Her satir icin  <slug>-<env>-last-success  ->  <slug>-v<version>
# --tag ile repo genelinde tek isaretci:  <env>-last-success -> <tag>
#
# NEDEN AYRI JOB: isaretci YALNIZCA bildirim basariyla gittikten sonra
# ilerlemeli. Ayni job icinde ilerletirsek, bildirim yarida kalan bir turun
# ticketlari da "gonderildi" sayilir ve bir daha asla raporlanmaz. prestage
# tarafindaki update-prestage-tag da tam olarak bu sebeple ayri bir job.
#
#   DRY_RUN=1  -> hicbir sey push etmez, ne yapacagini yazdirir
set -eu

_am_step="baslangic"
trap '_rc=$?; [ "$_rc" -eq 0 ] || echo "[advance-markers] HATA: \"${_am_step}\" adiminda cikis=${_rc}" >&2' EXIT

export GIT_TERMINAL_PROMPT=0
export GIT_ASKPASS=/bin/true

ENVNAME="${1:?kullanim: advance-markers.sh <stage|prod> --list <dosya> | --tag <tag>}"
MODE="${2:?kullanim: advance-markers.sh <stage|prod> --list <dosya> | --tag <tag>}"
ARG="${3:?kullanim: advance-markers.sh <stage|prod> --list <dosya> | --tag <tag>}"
DRY_RUN="${DRY_RUN:-0}"

case "$ENVNAME" in
  stage|prod) ;;
  *) echo "HATA: ortam stage|prod olmali (verilen: ${ENVNAME})" >&2; exit 1 ;;
esac

_am_step="uzak adres"
if [ "$DRY_RUN" != "1" ] && [ -n "${GIT_REMOTE:-}" ]; then
  # ELLE TOHUMLAMA ICIN. Gelistirici makinesinde GIT_PUSH_TOKEN ve ic adres
  # (10.10.0.70:8929) yok; oradan push normal "origin" uzerinden yapilir:
  #   GIT_REMOTE=origin sh scripts/ci/advance-markers.sh prod --list canli.txt
  REMOTE="$GIT_REMOTE"
elif [ "$DRY_RUN" != "1" ]; then
  : "${GIT_PUSH_TOKEN:?HATA: GIT_PUSH_TOKEN yok (elle calistiriyorsan GIT_REMOTE=origin ver)}"
  # PUSH ADRESI. gitlab.rngengine.com'un A kaydi 10.10.0.70, yani ic agdan
  # gelen istek dogrudan GitLab host'una gidiyor; cloudflared tunnel ve
  # Cloudflare Access araya GIRMIYOR. (Eskiden burada ic IP yaziliydi tam da
  # o Access 403'unden kacinmak icin; ayni sonuc artik DNS ile saglaniyor.)
  #
  # GIT_PUSH_HOST ile ezilir ve SEMA DAHIL verilebilir:
  #   gitlab.rngengine.com    -> https://gitlab.rngengine.com
  #   http://10.10.0.70:8929  -> aynen kullanilir
  # Sema KODA SABITLENMEMELI: adi "HOST" olan bir degiskene "10.10.0.70:8929"
  # verilip sema "https://" sabit olsaydi plain-HTTP porta TLS el sikismasi
  # yapilir ve istek patlardi.
  GIT_PUSH_HOST="${GIT_PUSH_HOST:-gitlab.rngengine.com}"
  case "$GIT_PUSH_HOST" in
    http://*|https://*) _git_base="$GIT_PUSH_HOST" ;;
    *)                  _git_base="https://${GIT_PUSH_HOST}" ;;
  esac
  if [ -n "${GIT_INTERNAL_HOST:-}" ]; then
    # Sessizce yok sayma: CI'da tanimli kalmis olabilir ve "neden hala eski
    # adrese gidiyor" avina cikilir.
    echo "⚠️  GIT_INTERNAL_HOST artik kullanilmiyor (${GIT_INTERNAL_HOST}); GIT_PUSH_HOST kullan." >&2
  fi
  : "${CI_PROJECT_PATH:?HATA: CI_PROJECT_PATH yok}"
  : "${CI_PROJECT_PATH:?HATA: CI_PROJECT_PATH yok}"
  REMOTE="${_git_base%%://*}://oauth2:${GIT_PUSH_TOKEN}@${_git_base#*://}/${CI_PROJECT_PATH}.git"
fi

git config --global --add safe.directory "${CI_PROJECT_DIR:-$(pwd)}" 2>/dev/null || true

# Hedef tag'lerin COMMIT'i lokalde olmali; yoksa add_marker atlar ve isaretci
# sessizce ilerlemez. --force: isaretciler yer degistiren tag'ler.
_am_step="tag fetch"
git fetch origin 'refs/tags/*:refs/tags/*' --force --quiet 2>/dev/null || true

REFS=""
N=0
SKIPPED=0

add_marker() {   # add_marker <isaretci-adi> <hedef-tag>
  _am_name="$1"; _am_target="$2"
  if ! git rev-parse -q --verify "${_am_target}^{commit}" >/dev/null 2>&1; then
    echo "⚠️  ${_am_name}: hedef ${_am_target} lokalde yok, atlandi." >&2
    SKIPPED=$((SKIPPED + 1))
    return 0
  fi
  # DRY_RUN'da LOKAL TAG DE OLUSTURMA: bu script gelistirici makinesinde de
  # calistiriliyor ve "deneme" calistirmasi reponun tag listesini kirletmemeli.
  if [ "$DRY_RUN" != "1" ]; then
    git tag -f "$_am_name" "${_am_target}^{commit}" >/dev/null
  fi
  REFS="$REFS refs/tags/${_am_name}"
  N=$((N + 1))
  echo "   ${_am_name} -> ${_am_target}"
}

case "$MODE" in
  --list)
    _am_step="liste okuma (${ARG})"
    [ -s "$ARG" ] || { echo "ℹ️  ${ARG} yok/bos; ilerletilecek isaretci yok."; exit 0; }
    # Dosyayi fd 3'ten oku: govdede git calistiginda stdin'i yemesin.
    while IFS='|' read -r SLUG VERSION _REST <&3; do
      [ -n "${SLUG:-}" ] || continue
      [ -n "${VERSION:-}" ] || { echo "⚠️  ${SLUG}: surum bos, atlandi." >&2; SKIPPED=$((SKIPPED + 1)); continue; }
      add_marker "${SLUG}-${ENVNAME}-last-success" "${SLUG}-v${VERSION}"
    done 3< "$ARG"
    ;;
  --tag)
    _am_step="tek isaretci (${ARG})"
    add_marker "${ENVNAME}-last-success" "$ARG"
    ;;
  *)
    echo "HATA: mod --list ya da --tag olmali (verilen: ${MODE})" >&2
    exit 1 ;;
esac

if [ "$N" -eq 0 ]; then
  echo "ℹ️  ilerletilecek isaretci yok (atlanan: ${SKIPPED})."
  exit 0
fi

if [ "$DRY_RUN" = "1" ]; then
  echo "ℹ️  (dry-run) ${N} isaretci push EDILMEDI (atlanan: ${SKIPPED})."
  exit 0
fi

# TEK push: 41 ref'i tek tek pushlamak hem yavas hem de yarida kalirsa
# isaretcilerin bir kismi ilerlemis olur.
_am_step="push (${N} isaretci)"
# shellcheck disable=SC2086
if ! git push -f "$REMOTE" $REFS 2>/tmp/am-push.err; then
  echo "[advance-markers] HATA: push basarisiz." >&2
  if [ -s /tmp/am-push.err ]; then
    sed -E 's#://[^@/]*@#://***@#g' /tmp/am-push.err | sed 's/^/    git: /' >&2
  else
    echo "    git: (stderr bos)" >&2
  fi
  rm -f /tmp/am-push.err
  exit 1
fi
rm -f /tmp/am-push.err
echo "✅ ${N} isaretci ilerletildi (atlanan: ${SKIPPED})."
