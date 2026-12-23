#!/bin/sh
# Sistemi ilk kez kurarken çalıştırılır: package.json sürümünden baseline
# tag'ini (v<version>) atar. git-cliff bump'ı bu tag'i referans alır.
#
# Kullanım:
#   sh scripts/tag-baseline.sh                 # dry-run (varsayılan)
#   sh scripts/tag-baseline.sh --push          # tag'i at ve pushla
#   sh scripts/tag-baseline.sh --local         # sadece lokal tag, push yok
#   sh scripts/tag-baseline.sh --version 1.0.0 # sürümü elle ver
#   sh scripts/tag-baseline.sh --ref <commit>  # tag'i başka commit'e at
#   sh scripts/tag-baseline.sh --force         # var olan tag'i ez
set -eu

APPLY=0
PUSH=0
FORCE=0
REF="HEAD"
FIXED_VERSION=""

while [ $# -gt 0 ]; do
  case "$1" in
    --push)    APPLY=1; PUSH=1 ;;
    --local)   APPLY=1; PUSH=0 ;;
    --force)   FORCE=1 ;;
    --version) shift; FIXED_VERSION="${1:?--version bir değer bekler}" ;;
    --ref)     shift; REF="${1:?--ref bir değer bekler}" ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *)         echo "Bilinmeyen seçenek: $1" >&2; exit 1 ;;
  esac
  shift
done

VERSION="${FIXED_VERSION:-$(node -p "require('./package.json').version")}"
TAG="v${VERSION}"

if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null 2>&1; then
  if [ "$FORCE" = "0" ]; then
    echo "⏭️  ${TAG} zaten var. Ezmek için --force."
    exit 0
  fi
  echo "⚠️  ${TAG} eziliyor (--force)."
fi

if [ "$APPLY" = "0" ]; then
  echo "ℹ️  (dry-run) Atılacak tag: ${TAG} -> $(git rev-parse --short "$REF")"
  echo "    Gerçekten atmak için: sh scripts/tag-baseline.sh --push"
  exit 0
fi

if [ "$FORCE" = "1" ]; then
  git tag -f -a "$TAG" -m "release ${TAG}" "$REF"
else
  git tag -a "$TAG" -m "release ${TAG}" "$REF"
fi
echo "✅ Lokal tag atıldı: ${TAG}"

if [ "$PUSH" = "1" ]; then
  if [ "$FORCE" = "1" ]; then
    git push --force origin "refs/tags/${TAG}"
  else
    git push origin "refs/tags/${TAG}"
  fi
  echo "✅ Pushlandı: ${TAG}"
fi
