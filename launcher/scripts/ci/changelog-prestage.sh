#!/bin/sh
# prestage'de çalışır: CHANGELOG.md + package.json versiyonunu günceller,
# commit'ler ve prestage'e pushlar. TAG ATMAZ (o iş stage'in).
#
# Modlar:
#   (varsayılan)  CI    -> yaz + commit + push
#   WRITE_ONLY=1        -> lokal yaz, commit/push yok
#   DRY_RUN=1           -> hiçbir dosyaya dokunma, sadece raporla
set -eu

# SESSIZ OLUMU ENGELLE. set -eu altinda bir guard ya da komut basarisiz
# oldugunda script hicbir sey yazmadan cikabiliyor; job'da yalnizca
# "exit code 1" goruluyor ve nerede oldugu anlasilmiyor. Bu trap en azindan
# cikis kodunu ve son adimi yazar. Ayrintisi icin job'da: sh -x <script>
_cp_step="baslangic"
trap '_rc=$?; [ "$_rc" -eq 0 ] || echo "[changelog-prestage] HATA: \"${_cp_step}\" adiminda cikis=${_rc}" >&2' EXIT

export GIT_TERMINAL_PROMPT=0
export GIT_ASKPASS=/bin/true
export HUSKY=0

DRY_RUN="${DRY_RUN:-0}"
WRITE_ONLY="${WRITE_ONLY:-0}"
BRANCH="${CI_COMMIT_BRANCH:-prestage}"
TIMEOUT="timeout 120"
CH="CHANGELOG.md"

LOCAL=0
[ "$DRY_RUN" = "1" ] && LOCAL=1
[ "$WRITE_ONLY" = "1" ] && LOCAL=1

if [ "$LOCAL" = "0" ]; then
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

if [ "$LOCAL" = "0" ]; then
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
    echo "[changelog-prestage] HATA: tag fetch basarisiz (cikis=${_cp_fetch_rc})" >&2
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

echo "CHANGELOG_SHA=$(git rev-parse HEAD)" > changelog.env

CUR_VERSION="$(node -p "require('./package.json').version")"
# Surum tam olarak vN.N.N (opsiyonel -rc1 / +build eki) olmali.
# TAM ESLESME SART: capa olmadan "v1.2.3.4" gibi bozuk bir tag de gecer ve
# surum siralamasinda "v1.0.1"in USTUNE cikip sonucu ele gecirir. Tek bir
# hatali tag butun secimi bozar.
LAST_TAG=$(git tag -l 'v[0-9]*' --sort=-v:refname \
  | grep -xE 'v[0-9]+\.[0-9]+\.[0-9]+([-+].*)?' | head -n1)

if [ -z "$LAST_TAG" ]; then
  echo "⏭️  Baseline tag yok. Önce: sh scripts/tag-baseline.sh --push"
  exit 0
fi

NEW_COMMITS=$(git rev-list --count "${LAST_TAG}..HEAD" 2>/dev/null || echo 0)

# Bekleyen blok = CHANGELOG'un en üstündeki, karşılığında git tag'i OLMAYAN bölüm.
if [ -f "$CH" ]; then
  PENDING=$(awk '/^## \[/{gsub(/^## \[|\].*$/,""); print; exit}' "$CH")
else
  PENDING=""
fi
if [ -n "$PENDING" ] && git rev-parse -q --verify "refs/tags/${PENDING}" >/dev/null 2>&1; then
  PENDING=""
fi

if [ "$NEW_COMMITS" = "0" ]; then
  if [ -z "$PENDING" ]; then
    echo "ℹ️  ${LAST_TAG} sonrası yeni commit yok."
    exit 0
  fi
  NEXT_TAG=""
else
  NEXT=$($CLIFF --bumped-version "${LAST_TAG}~1..HEAD" 2>/dev/null || echo "")
  if [ -z "$NEXT" ]; then
    echo "ℹ️  Bump hesaplanamadı (conventional commit yok mu?)."
    exit 0
  fi
  case "$NEXT" in
    v*) NEXT_TAG="$NEXT" ;;
    *)  NEXT_TAG="v${NEXT}" ;;
  esac
  [ "$NEXT_TAG" != "$LAST_TAG" ] || NEXT_TAG=""
fi

CH_SRC="$CH"
if [ ! -f "$CH" ]; then
  if [ "$DRY_RUN" = "1" ]; then
    CH_SRC=.cliff-empty.md
    printf '# Changelog\n\nTüm önemli değişiklikler bu dosyada belgelenir.\n\n' > "$CH_SRC"
  else
    printf '# Changelog\n\nTüm önemli değişiklikler bu dosyada belgelenir.\n\n' > "$CH"
  fi
fi

: > .cliff-section.md
if [ -n "$NEXT_TAG" ]; then
  $CLIFF --tag "$NEXT_TAG" --unreleased --strip header "${LAST_TAG}..HEAD" \
    > .cliff-section.md 2>/dev/null || : > .cliff-section.md
fi

# [başlık] + [yeni bekleyen blok] + [eski release'ler]
awk '/^## \[/{exit} {print}' "$CH_SRC"        > .cliff-merged.md
cat .cliff-section.md                        >> .cliff-merged.md
if [ -n "$PENDING" ]; then
  awk '/^## \[/{n++} n>=2{print}' "$CH_SRC"  >> .cliff-merged.md
else
  awk '/^## \[/{f=1} f{print}' "$CH_SRC"     >> .cliff-merged.md
fi

NEXT_VERSION="${NEXT_TAG#v}"
PKG_CHANGED=0
if [ -n "$NEXT_TAG" ] && [ "$NEXT_VERSION" != "$CUR_VERSION" ]; then
  PKG_CHANGED=1
  if [ "$DRY_RUN" != "1" ]; then
    npm version "$NEXT_VERSION" --no-git-tag-version --allow-same-version >/dev/null
    git add package.json package-lock.json 2>/dev/null || git add package.json
  fi
fi

CH_CHANGED=0
if ! cmp -s .cliff-merged.md "$CH_SRC"; then
  CH_CHANGED=1
  if [ "$DRY_RUN" != "1" ]; then
    mv -f .cliff-merged.md "$CH"
    git add "$CH"
  fi
fi
rm -f .cliff-merged.md .cliff-section.md .cliff-empty.md

if [ "$CH_CHANGED" = "0" ] && [ "$PKG_CHANGED" = "0" ]; then
  echo "ℹ️  Güncellenecek bir şey yok."
  exit 0
fi

SUMMARY="${NEXT_TAG:-<temizlendi>} (changelog=${CH_CHANGED} pkg=${PKG_CHANGED}, ${NEW_COMMITS} commit)"

if [ "$DRY_RUN" = "1" ]; then
  echo "ℹ️  (dry-run) hiçbir dosyaya dokunulmadı: ${SUMMARY}"
  exit 0
fi
if [ "$WRITE_ONLY" = "1" ]; then
  echo "✅ Dosyalar yazıldı (commit/push yok): ${SUMMARY}"
  echo "ℹ️  git diff --cached ile gözden geçir."
  exit 0
fi

# DİKKAT: Mesaja "[skip ci]" YAZMA — commit mesajı stage'e de taşınır ve
# fast-forward merge'de tüm stage pipeline'ını sessizce atlatır.
git commit --no-verify \
  -m "chore(release): ${NEXT_VERSION:-$CUR_VERSION} sürüm ve changelog güncellendi" \
  -m "$SUMMARY"

echo "⬆️  ${BRANCH} branch'ine pushlanıyor..."
if ! $TIMEOUT git push -o ci.skip "$REMOTE" "HEAD:refs/heads/${BRANCH}" 2>/tmp/push.err \
   && ! $TIMEOUT git push "$REMOTE" "HEAD:refs/heads/${BRANCH}" 2>>/tmp/push.err; then
  cat /tmp/push.err >&2
  if grep -q "protected branches" /tmp/push.err; then
    echo >&2
    echo "❌ Token '${BRANCH}' korumalı branch'ine push edemiyor." >&2
    echo "   Settings > Repository > Protected branches > ${BRANCH} >" >&2
    echo "   'Allowed to push and merge' listesine token'ın rolünü ekle." >&2
  fi
  exit 1
fi

echo "CHANGELOG_SHA=$(git rev-parse HEAD)" > changelog.env
echo "✅ Güncellendi (SHA: $(git rev-parse --short HEAD)): ${SUMMARY}"
