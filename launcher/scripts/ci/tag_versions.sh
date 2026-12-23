#!/bin/sh
# stage'de çalışır: SADECE tag atar. Hiçbir dosyaya dokunmaz, commit atmaz.
# Bu sayede stage korumalı bir branch olabilir.
#
# Çıktılar:
#   tag.env       -> NAME, VERSION, TAG (dotenv; build/deploy job'ları kullanır)
#   new-tags.txt  -> atılan tag (yoksa boş)
set -eu

# SESSIZ OLUMU ENGELLE. set -eu altinda bir guard ya da komut basarisiz
# oldugunda script hicbir sey yazmadan cikabiliyor; job'da yalnizca
# "exit code 1" goruluyor ve nerede oldugu anlasilmiyor. Bu trap en azindan
# cikis kodunu ve son adimi yazar. Ayrintisi icin job'da: sh -x <script>
_cp_step="baslangic"
trap '_rc=$?; [ "$_rc" -eq 0 ] || echo "[tag_versions] HATA: \"${_cp_step}\" adiminda cikis=${_rc}" >&2' EXIT

export GIT_TERMINAL_PROMPT=0
export GIT_ASKPASS=/bin/true
export HUSKY=0

DRY_RUN="${DRY_RUN:-0}"
TIMEOUT="timeout 120"
CH="CHANGELOG.md"

if [ "$DRY_RUN" != "1" ]; then
  : "${GIT_PUSH_TOKEN:?HATA: GIT_PUSH_TOKEN yok}"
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
else
  REMOTE="$(git remote get-url origin 2>/dev/null || echo '')"
fi

git config --global --add safe.directory "${CI_PROJECT_DIR:-$(pwd)}"

if [ "$DRY_RUN" != "1" ]; then
  if [ "$(git rev-parse --is-shallow-repository)" = "true" ]; then
    $TIMEOUT git fetch --unshallow "$REMOTE" || $TIMEOUT git fetch --depth=1000 "$REMOTE"
  fi
  # --force SART: sunucuda YER DEGISTIREN tag'ler var (orn. prestage-last-success
  # update-prestage-tag tarafindan force-push ediliyor). Yerel kopya farkliysa
  # git fetch --force olmadan reddeder ve cikis 1 verir:
  #   ! [rejected] ... (would clobber existing tag)
  # .gitlab-ci.yml'deki tag fetch cagrilari zaten --force kullaniyordu;
  # script'lerde eksikti.
  _cp_step="tag fetch (${GIT_PUSH_HOST:-?})"
  # "if ! cmd" icinde $? komutun DEGIL olumsuzlamanin kodudur;
  # gercek kod icin komut ayri calistirilip $? hemen yakalaniyor.
  set +e
  $TIMEOUT git fetch "$REMOTE" 'refs/tags/*:refs/tags/*' --force --quiet 2>/tmp/cp-fetch.err
  _cp_fetch_rc=$?
  set -e
  if [ "$_cp_fetch_rc" -ne 0 ]; then
    echo "[tag_versions] HATA: tag fetch basarisiz (cikis=${_cp_fetch_rc})" >&2
    # Maskeleme token DEGERINI kullanmaz: ozel karakter iceriyorsa
    # sed patlar ve mesaj sessizce kaybolur. Url kimligi desenle maskeleniyor.
    if [ -s /tmp/cp-fetch.err ]; then
      sed -E 's#://[^@/]*@#://***@#g' /tmp/cp-fetch.err | sed 's/^/    git: /' >&2
    else
      echo "    git: (stderr bos)" >&2
    fi
  fi
  [ "$_cp_fetch_rc" -eq 0 ] || exit 1
fi

if [ -n "${CLIFF_BIN:-}" ]; then CLIFF="$CLIFF_BIN"
elif command -v git-cliff >/dev/null 2>&1; then CLIFF="git-cliff"
elif npx --no-install git-cliff --version >/dev/null 2>&1; then CLIFF="npx --no-install git-cliff"
else echo "❌ git-cliff bulunamadı (alpine ise glibc image'a geç)."; exit 1; fi
echo "ℹ️  $($CLIFF --version)"

NAME="$(node -p "require('./package.json').name")"
CUR_VERSION="$(node -p "require('./package.json').version")"
# Surum tam olarak vN.N.N (opsiyonel -rc1 / +build eki) olmali.
# TAM ESLESME SART: capa olmadan "v1.2.3.4" gibi bozuk bir tag de gecer ve
# surum siralamasinda "v1.0.1"in USTUNE cikip sonucu ele gecirir. Tek bir
# hatali tag butun secimi bozar.
LAST_TAG=$(git tag -l 'v[0-9]*' --sort=-v:refname \
  | grep -xE 'v[0-9]+\.[0-9]+\.[0-9]+([-+].*)?' | head -n1)

: > new-tags.txt
NEW_TAG=""

if [ -z "$LAST_TAG" ]; then
  NEW_VERSION="$CUR_VERSION"
  NEW_TAG="v${NEW_VERSION}"
  echo "🌱 baseline -> ${NEW_TAG}"
else
  NEW_COMMITS=$(git rev-list --count "${LAST_TAG}..HEAD" 2>/dev/null || echo 0)
  if [ "$NEW_COMMITS" = "0" ]; then
    echo "⏭️  Yeni commit yok (${LAST_TAG})."
    NEW_VERSION="$CUR_VERSION"
  else
    if git rev-parse -q --verify "${LAST_TAG}~1" >/dev/null 2>&1; then
      BUMP_RANGE="${LAST_TAG}~1..HEAD"
    else
      BUMP_RANGE=""
    fi
    # shellcheck disable=SC2086
    NEXT=$($CLIFF --bumped-version $BUMP_RANGE 2>/dev/null || echo "")
    if [ -z "$NEXT" ]; then
      echo "ℹ️  Bump hesaplanamadı."
      NEW_VERSION="$CUR_VERSION"
    else
      case "$NEXT" in
        v*) CAND="$NEXT" ;;
        *)  CAND="v${NEXT}" ;;
      esac
      if [ "$CAND" = "$LAST_TAG" ]; then
        echo "⏭️  Sürüm değişmedi (${LAST_TAG})."
        NEW_VERSION="${LAST_TAG#v}"
      else
        NEW_TAG="$CAND"
        NEW_VERSION="${NEW_TAG#v}"
        echo "🏷️  ${LAST_TAG} -> ${NEW_TAG}  (${NEW_COMMITS} commit)"
      fi
    fi
  fi
fi

{
  echo "NAME=${NAME}"
  echo "VERSION=${NEW_VERSION}"
  [ -n "$NEW_TAG" ] && echo "TAG=${NEW_TAG}"
} > tag.env

if [ -z "$NEW_TAG" ]; then
  echo "ℹ️  Release'lik değişiklik yok."
elif [ "$DRY_RUN" = "1" ]; then
  echo "$NEW_TAG" >> new-tags.txt
  echo "ℹ️  (dry-run) Atılacak tag: ${NEW_TAG}"
else
  NOTES=$(awk -v want="## [${NEW_TAG}]" '
    index($0, want)==1 {f=1; next}
    f && /^## \[/ {exit}
    f {print}
  ' "$CH" 2>/dev/null || echo "")
  [ -n "$NOTES" ] || NOTES="(changelog bulunamadı)"

  git tag -a "$NEW_TAG" -m "release ${NEW_TAG}" -m "$NOTES"

  if ! $TIMEOUT git push "$REMOTE" "refs/tags/${NEW_TAG}" 2>/tmp/push.err; then
    cat /tmp/push.err >&2
    if grep -qi "protected tag\|not allowed to create" /tmp/push.err; then
      echo >&2
      echo "❌ Token '${NEW_TAG}' tag'ini oluşturamıyor." >&2
      echo "   Settings > Repository > Protected tags > 'Allowed to create'" >&2
    fi
    exit 1
  fi
  echo "$NEW_TAG" >> new-tags.txt
  echo "✅ Tag pushlandı: ${NEW_TAG}"
fi

echo "--- tag.env ---"; cat tag.env
