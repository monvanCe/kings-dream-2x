#!/bin/sh
# ---------------------------------------------------------------------------
# smoke-test.sh — imaji DEPLOY ETMEDEN once gercekten calistirip dogrular.
#
# NEDEN VAR:
#   Swarm healthcheck'i "curl /" yapiyor ve nginx'in SPA geri donusu
#   (try_files $uri $uri/ /index.html) yuzunden bu HER ZAMAN 200 doner --
#   asset'ler tamamen kirik olsa bile. Yani:
#
#     - bozuk imaj healthcheck'ten GECER
#     - swarm "deploy basarili" der
#     - update_config.failure_action: rollback HIC TETIKLENMEZ
#     - hata ancak tarayicida "Failed to load module script ... MIME type
#       text/html" olarak gorunur, yani kullanicida
#
#   12 Kas 2026'da tam bu yasandi. Prod'u test etmenin tek yolu prod'a
#   deploy etmekti; bu script o zinciri kiriyor.
#
# NE YAPAR:
#   1. Imaji gecici bir konteynerde ayaga kaldirir (yalnizca 127.0.0.1)
#   2. index.html'i alir
#   3. Icindeki HER script/css referansini tek tek ister
#   4. Donen MIME tipini kontrol eder -- HTML donduyse yol yanlistir
#
# Gerekli: IMAGE_REF (ya da IMAGE_NAME + VERSION)
#
# NOT: Bu test konteynerin KENDI ICINDE tutarli olup olmadigini olcer.
# VITE_BASE goreli ("./") ya da kok ("/") oldugu surece gecerlidir. Eger
# bir gun "/play/" gibi bir onek kullanilir ve o onek edge nginx tarafindan
# soyuluyorsa, bu test yanlis yere basarisiz olur -- o durumda onegi burada
# da hesaba katmak gerekir.
# ---------------------------------------------------------------------------
set -eu

IMAGE_REF="${IMAGE_REF:-${IMAGE_NAME:?IMAGE_NAME yok}:${VERSION:?VERSION yok}}"
NAME="smoke-$$"
WAIT_SECONDS="${SMOKE_WAIT:-30}"

cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

echo "🔍 Duman testi: ${IMAGE_REF}"

# Yalnizca 127.0.0.1'e bagla: runner'da disariya acik bir port birakma.
docker run -d --rm --name "$NAME" -p 127.0.0.1:0:80 "$IMAGE_REF" >/dev/null
PORT=$(docker port "$NAME" 80 | head -1 | sed 's/.*://')
[ -n "$PORT" ] || { echo "HATA: konteyner portu alinamadi"; exit 1; }
BASE="http://127.0.0.1:${PORT}"

# Hazir olmasini bekle
i=0
while [ "$i" -lt "$WAIT_SECONDS" ]; do
  curl -fsS -o /dev/null "$BASE/" 2>/dev/null && break
  i=$((i + 1)); sleep 1
done
[ "$i" -lt "$WAIT_SECONDS" ] || { echo "HATA: nginx ${WAIT_SECONDS}sn icinde cevap vermedi"; exit 1; }

HTML=$(curl -fsS "$BASE/")
echo "   index.html alindi ($(printf '%s' "$HTML" | wc -c) bayt)"

# index.html'deki tum yerel varlik referanslarini cikar.
# http(s):// ile baslayanlar DISLANIR - onlar CDN'e gider, bu test onlari
# dogrulayamaz (ve dogrulamamali: CDN ayri bir sistem).
REFS=$(printf '%s' "$HTML" \
  | grep -oE '(src|href)="[^"]+\.(js|css)"' \
  | sed -E 's/^(src|href)="//; s/"$//' \
  | grep -vE '^https?://' \
  | sort -u)

if [ -z "$REFS" ]; then
  echo "HATA: index.html'de yerel js/css referansi YOK."
  echo "      Build bos mu cikti, yoksa her sey mutlak CDN adresine mi gidiyor?"
  printf '%s\n' "$HTML" | head -20
  exit 1
fi

FAIL=0
for REF in $REFS; do
  # "./assets/x.js" -> "/assets/x.js" ; "assets/x.js" -> "/assets/x.js"
  URL_PATH=$(printf '%s' "$REF" | sed 's|^\./||; s|^|/|; s|^//|/|')
  CT=$(curl -fsS -o /dev/null -w '%{content_type}' "${BASE}${URL_PATH}" 2>/dev/null || echo "ISTEK-BASARISIZ")
  CODE=$(curl -s -o /dev/null -w '%{http_code}' "${BASE}${URL_PATH}")

  case "$REF" in
    *.js)  EXPECT="javascript" ;;
    *.css) EXPECT="css" ;;
  esac

  case "$CT" in
    *"$EXPECT"*)
      printf '   ✅ %-45s %s\n' "$URL_PATH" "$CT"
      ;;
    *text/html*)
      printf '   ❌ %-45s HTML dondu (kod %s)\n' "$URL_PATH" "$CODE"
      echo "      Dosya o yolda YOK; nginx SPA geri donusuyle index.html verdi."
      echo "      Tarayicida bu sunu uretir: 'Failed to load module script ...'"
      FAIL=1
      ;;
    *)
      printf '   ❌ %-45s beklenen=%s gelen=%s (kod %s)\n' "$URL_PATH" "$EXPECT" "$CT" "$CODE"
      FAIL=1
      ;;
  esac
done

if [ "$FAIL" != "0" ]; then
  echo
  echo "❌ Duman testi BASARISIZ - bu imaj deploy EDILMEMELI."
  echo "   Imajdaki gercek dosya duzeni:"
  docker exec "$NAME" sh -c 'ls -la /usr/share/nginx/html/ && echo "--- assets ---" && ls /usr/share/nginx/html/assets/ 2>/dev/null | head' \
    | sed 's/^/     /' || true
  exit 1
fi

echo "✅ Duman testi gecti: tum varliklar dogru MIME tipiyle servis ediliyor."
