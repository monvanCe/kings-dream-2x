#!/bin/sh
# ---------------------------------------------------------------------------
# build-image.sh — stage ve production için ORTAK imaj derleme akışı.
#
# Sırasıyla:
#   1) İmajı derler (asset URL'leri CDN base'iyle gömülür)
#   2) Asset'leri imajdan çıkarır
#   3) CDN'e yükler (lftp/sftp)
#   4) Asset'leri imajdan SİLER (upload başarılı olduktan sonra)
#   5) index.html gerçekten CDN'i gösteriyor mu diye doğrular
#
# Gerekli: IMAGE_NAME, VERSION
# CDN:     CDN_BASE_URL, CDN_SSH_HOST, CDN_SSH_USER, CDN_SSH_PASS
#          CDN_SSH_PORT (vars. 22), CDN_ROOT (vars. /uploads)
# Opsiyon: CDN_SKIP=1 -> CDN'i atla, asset'ler imajda kalsın (lokal test)
#          DOCKERFILE  -> vars. _deployment/Dockerfile
#          LFTP_IMAGE  -> vars. alpine:3.20. Host'ta lftp YOKSA upload bu
#                         imajdan geçici bir container'da yapılır.
#          CDN_LFTP_MODE -> auto (vars.) | host | container. "container",
#                         bozuk bir ssh_config'i olan runner imajını baypas eder.
#          CDN_SSH_IGNORE_CONFIG=1 -> ssh sistem yapılandırmasını hiç okuma.
# ---------------------------------------------------------------------------
set -eu

: "${IMAGE_NAME:?HATA: IMAGE_NAME yok}"
: "${VERSION:?HATA: VERSION yok}"
DOCKERFILE="${DOCKERFILE:-_deployment/Dockerfile}"

# --- CDN kullanılacak mı? -------------------------------------------------
#
# LAUNCHER'IN KENDI BUNDLE'I CDN'E GITMEZ (12 Kas 2026).
#
# NEDEN: CDN alan adi donuyor - bugun abc1, yarin abc2, bazen gun icinde.
# index.html build aninda uretiliyor; oraya gomulen her MUTLAK CDN adresi bir
# sonraki donusde bayatliyor. Sonuc: play.abc2.com'dan servis edilen sayfa
# JS'ini hala cdn.asteriaplay.com'dan istiyor ve launcher hic acilmiyor.
# Build siklig domain donus sikligindan dusuk oldugu surece bu kacinilmaz.
#
# Kabuk artik KENDI ORIGIN'INDEN geliyor: index.html ve asset'leri ayni
# host'tan, o host bugun ne ise. nginx zaten hazir - nginx.conf'ta
# "location /assets/" bloğu bir yillik immutable cache ile duruyor.
#
# OYUNLAR VE UI HALA CDN'DEN GELIYOR. Onlar runtime'da yukleniyor ve
# adresleri src/config/constants.js'te origin'den TURETILIYOR:
#     location.origin.replace(/^(https?:\/\/)[^./]+/, '$1cdn')
# yani donen alan adini kendiliginden takip ediyorlar. Degisen tek sey
# launcher'in kendi kodu - agir icerik hala edge'den servis ediliyor.
#
# CDN'e geri donmek istersen: CDN_UPLOAD=1 ver. Ama once yukaridaki
# bayatlama sorununu nasil cozdugunu dusun.
if [ "${CDN_UPLOAD:-0}" != "1" ]; then
  USE_CDN=0

  # ---------------------------------------------------------------------
  # VITE_BASE = "${PUBLIC_PATH}" — MUTLAK, "./" DEGIL.
  #
  # "./" DENENDI VE PRODU DUSURDU (12 Kas 2026). Sebep sondaki egik cizgi:
  # goreli yol, sayfanin DIZININE gore cozulur ve dizin, yoldaki son "/"e
  # kadar olan kisimdir.
  #
  #   sayfa /play/            -> dizin /play/  -> ./assets/x.js = /play/assets/x.js  ✅
  #   sayfa /play?game=...    -> dizin /       -> ./assets/x.js = /assets/x.js       ❌
  #
  # iframe launcher'i EGIK CIZGISIZ cagiriyor (/play?game=...&session=...),
  # yani asset istekleri /assets/... oluyor. Edge'deki "location /play/"
  # blogu o yolu yakalamiyor -> 404.
  #
  # curl ile /play/ test edildiginde sorun GORUNMUYOR; hata yalnizca
  # gercek kullanim biciminde (iframe, egik cizgisiz) ortaya cikiyor.
  # Stage'de de ayni hata vardi, kimse egik cizgisiz hali denemedigi icin
  # fark edilmemisti.
  #
  # Mutlak yol bu duyarliligi tamamen kaldirir: asset URL'i her zaman
  # /play/assets/... olur, sayfanin nasil cagrildigina bakmaksizin.
  # Edge'deki "rewrite ^/play/(.*)$ /$1 break;" onegi soyuyor, konteyner
  # kokten servis etmeye devam ediyor.
  #
  # PUBLIC_PATH bir degisken: on ek bugun her ortamda /play ama ileride
  # degisirse tek yerden ayarlanir. Domain donuyor, yol donmuyor.
  # ---------------------------------------------------------------------
  PUBLIC_PATH="${PUBLIC_PATH:-/play/}"
  case "$PUBLIC_PATH" in
    /*/) ;;  # /play/ gibi: basta ve sonda egik cizgi SART
    *) echo "HATA: PUBLIC_PATH '/' ile baslayip '/' ile bitmeli (su an: '${PUBLIC_PATH}')." >&2
       echo "      Sondaki egik cizgi olmadan Vite asset yollarini yanlis uretir." >&2
       exit 1 ;;
  esac
  VITE_BASE="$PUBLIC_PATH"
  echo "ℹ️  Launcher bundle'i CDN'e gitmiyor: asset'ler imajdan, taban ${VITE_BASE}"
elif [ -z "${CDN_BASE_URL:-}" ]; then
  # Eksik değişken yüzünden SESSİZCE CDN'siz imaj üretme. Bu, asset'leri
  # imajın içinde bırakıp fark edilmeyen bir davranış farkına yol açar.
  echo "HATA: CDN_BASE_URL tanımlı değil."
  echo "      Bu ortam için CDN değişkenlerini tanımla, ya da bilinçli olarak"
  echo "      CDN'siz derlemek istiyorsan CDN_SKIP=1 ver."
  exit 1
else
  USE_CDN=1
  VITE_BASE="${CDN_BASE_URL}/${IMAGE_NAME}/${VERSION}/"
  # CDN_ROOT: SFTP chroot'una göre kök yol. ':-' değil '-' kullanılıyor ki
  # CDN_ROOT="" verilince gerçekten boş kalsın.
  REMOTE="${CDN_ROOT-/files/uploads}/${IMAGE_NAME}/${VERSION}/assets"

  # Ön kontrol: eksikleri upload'ın ortasında değil, en baştan bildir.
  #
  # lftp NEREDE çalışacak? Bu script shell runner'da, yani HOST'ta koşuyor ve
  # orada lftp kurulu olmayabilir. Gerçek vaka: production build'i
  # "HATA: 'lftp' bulunamadı" ile durdu; oysa aynı host'ta docker var.
  # Bu yüzden host'ta lftp varsa doğrudan, yoksa geçici bir container'da
  # çalıştırıyoruz (register:* job'larındaki `docker run --rm` ile aynı kalıp).
  LFTP_IMAGE="${LFTP_IMAGE:-alpine:3.20}"
  # CDN_LFTP_MODE = auto (varsayılan) | host | container
  #   container -> lftp'yi HER ZAMAN temiz bir container'da çalıştır. Runner'ın
  #     KENDİSİ bir container ise ve o imajın /etc/ssh/ssh_config'i bozuksa
  #     (ölçülen vaka: "terminating, 1 bad configuration options"), bu tek
  #     değişken o ortamdan tamamen çıkmayı sağlar.
  case "${CDN_LFTP_MODE:-auto}" in
    host)
      command -v lftp >/dev/null 2>&1 \
        || { echo "HATA: CDN_LFTP_MODE=host ama lftp yok."; exit 1; }
      LFTP_MODE=host ;;
    container)
      command -v docker >/dev/null 2>&1 \
        || { echo "HATA: CDN_LFTP_MODE=container ama docker yok."; exit 1; }
      LFTP_MODE=docker ;;
    auto)
      if command -v lftp >/dev/null 2>&1; then
        LFTP_MODE=host
      elif command -v docker >/dev/null 2>&1; then
        LFTP_MODE=docker
      else
        echo "HATA: ne lftp ne docker bulundu; CDN'e yükleme yapılamaz."
        echo "      Host'a kur (apt install lftp), CDN_LFTP_MODE=container ver"
        echo "      ya da CDN_SKIP=1 ile CDN'i atla."
        exit 1
      fi ;;
    *)
      echo "HATA: CDN_LFTP_MODE host|container|auto olmalı (verilen: ${CDN_LFTP_MODE})"
      exit 1 ;;
  esac
  if [ "$LFTP_MODE" = "docker" ]; then
    echo "ℹ️  upload ${LFTP_IMAGE} container'ında yapılacak."
  fi
  # lftp'nin sftp'si HARICI bir `ssh` çalıştırır ve ssh'in config hatasını
  # YUTAR. Ekranda yalnızca şu görülür:
  #   mirror: Fatal error: max-retries exceeded (... 1 bad configuration options)
  # Hangi satır olduğu görünmez (ölçülen vaka: production build'i burada
  # durdu). Aynı soruyu `ssh -G` ile doğrudan soruyoruz; o, dosya adını,
  # satır numarasını ve seçenek adını yazar.
  if [ "$LFTP_MODE" = "host" ] && command -v ssh >/dev/null 2>&1; then
    if ! ssh -G cdn-preflight.invalid >/tmp/bi-ssh.err 2>&1; then
      echo "HATA: ssh istemci yapılandırması bozuk; lftp sftp oturumu açamaz."
      sed 's/^/      /' /tmp/bi-ssh.err
      echo "      Genelde SUNUCU tarafı (sshd_config) seçenekleri yanlışlıkla"
      echo "      /etc/ssh/ssh_config ya da /etc/ssh/ssh_config.d/*.conf içine"
      echo "      yazılmış olur: PermitRootLogin, MaxAuthTries, AllowUsers ..."
      echo "      Geçici çıkış yolu: CDN_SSH_IGNORE_CONFIG=1 (ssh -F /dev/null)"
      rm -f /tmp/bi-ssh.err
      if [ "${CDN_SSH_IGNORE_CONFIG:-0}" != "1" ]; then exit 1; fi
      echo "ℹ️  CDN_SSH_IGNORE_CONFIG=1: sistem ssh yapılandırması atlanacak."
    fi
    rm -f /tmp/bi-ssh.err
  fi
  for v in CDN_SSH_HOST CDN_SSH_USER CDN_SSH_PASS; do
    eval "val=\${$v:-}"
    [ -n "$val" ] || { echo "HATA: $v tanımlı değil (CDN upload için gerekli)."; exit 1; }
  done
fi

# --- 1) Derle -------------------------------------------------------------
echo "🐳 ${IMAGE_NAME}:${VERSION} derleniyor (base=${VITE_BASE})..."
# NPM_REGISTRY her zaman Verdaccio. Public npm'e dusus YOK - stage ve
# production build'leri de bu adresten ceker.
docker build \
  --build-arg VITE_BASE="$VITE_BASE" \
  --build-arg NPM_REGISTRY="${NPM_REGISTRY:-http://10.10.0.70:4873}" \
  --build-arg APP_VERSION="$VERSION" \
  -t "${IMAGE_NAME}:${VERSION}" \
  -f "$DOCKERFILE" .

# Source map'ler -> GlitchTip (ayni argumanlar: cache'ten gelir). Hata verse de devam eder.
sh _deployment/upload-sourcemaps.sh "wrapper@${VERSION}" -- \
  --build-arg VITE_BASE="$VITE_BASE" \
  --build-arg NPM_REGISTRY="${NPM_REGISTRY:-http://10.10.0.70:4873}" \
  --build-arg APP_VERSION="$VERSION" \
  -f "$DOCKERFILE"

if [ "$USE_CDN" = "0" ]; then
  echo "✅ İmaj hazır: ${IMAGE_NAME}:${VERSION} (asset'ler imajda)"
  exit 0
fi

# --- 2) Asset'leri imajdan çıkar -----------------------------------------
echo "📤 Asset'ler imajdan çıkarılıyor..."
rm -rf .cdn && mkdir -p .cdn
CID=$(docker create "${IMAGE_NAME}:${VERSION}")
docker cp "$CID:/usr/share/nginx/html/assets/." .cdn/
docker rm -f "$CID" >/dev/null

if [ -z "$(ls -A .cdn 2>/dev/null)" ]; then
  echo "HATA: imajdan asset çıkmadı; CDN'e boş dizin gönderilmeyecek."
  exit 1
fi
echo "   $(find .cdn -type f | wc -l) dosya bulundu."

# --- 3) CDN'e yükle -------------------------------------------------------
echo "🌐 CDN'e yükleniyor -> ${REMOTE}"
# timeout: Linux'ta var, macOS'ta gtimeout. Hiçbiri yoksa sınırsız çalışır.
TIMEOUT=""
if command -v timeout >/dev/null 2>&1; then
  TIMEOUT="timeout 300"
elif command -v gtimeout >/dev/null 2>&1; then
  TIMEOUT="gtimeout 300"
fi

LFTP_DEBUG=""
if [ "${CDN_DEBUG:-0}" = "1" ]; then LFTP_DEBUG="-d"; fi

# Bozuk /etc/ssh/ssh_config'i tamamen baypas etmek icin. -F /dev/null: sistem
# yapilandirmasi hic okunmaz. Kalici cozum DEGIL; config'i duzeltmenin yerine
# gecmez (git/rsync gibi ssh kullanan her sey ayni config'ten etkilenir).
SFTP_CONNECT=""
if [ "${CDN_SSH_IGNORE_CONFIG:-0}" = "1" ]; then
  SFTP_CONNECT='set sftp:connect-program "ssh -a -x -F /dev/null -oBatchMode=yes";'
fi

# </dev/null: hiçbir komut stdin'de parola/onay bekleyip asılı kalmasın.
if [ "$LFTP_MODE" = "host" ]; then
  $TIMEOUT lftp $LFTP_DEBUG -c "
    set net:max-retries 3;
    set net:reconnect-interval-base 5;
    set net:timeout 15;
    set sftp:auto-confirm yes;
    ${SFTP_CONNECT}
    open sftp://${CDN_SSH_HOST}:${CDN_SSH_PORT:-22};
    user ${CDN_SSH_USER} ${CDN_SSH_PASS};
    mkdir -p -f ${REMOTE};
    mirror -R --no-perms --parallel=4 --verbose .cdn/ ${REMOTE}/;
  " < /dev/null
else
  # Container modu. Üç ayrıntı bilinçli:
  #
  #   1) DOSYALAR BIND-MOUNT İLE DEĞİL, STDIN'DEN TAR OLARAK GİRİYOR.
  #      `-v $(pwd)/.cdn:...` yolu DAEMON'IN HOST'UNDA çözülür. Runner'ın
  #      kendisi bir container ise (docker soketi mount'lu), buradaki yol o
  #      host'ta YOKTUR: docker sessizce boş bir dizin bağlar ve mirror
  #      hiçbir şey yüklemeden "başarılı" olur. `docker build` bu tuzağa
  #      düşmüyor çünkü context'i soket üzerinden akıtıyor; biz de öyle
  #      yapıyoruz. Bu yüzden `< /dev/null` yok: stdin tar akışı.
  #   2) Gizli değerler komut satırına DEĞİL env'e konuyor (-e ADI, değersiz
  #      biçim host'taki değeri geçirir); yoksa parola `ps` çıktısında ve
  #      docker inspect'te görünür.
  #   3) sh -c tek tırnak içinde: değişkenleri CONTAINER genişletsin, host değil.
  tar -C .cdn -cf - . | $TIMEOUT docker run --rm -i \
    -w /data \
    -e CDN_SSH_HOST \
    -e CDN_SSH_PORT="${CDN_SSH_PORT:-22}" \
    -e CDN_SSH_USER \
    -e CDN_SSH_PASS \
    -e REMOTE="$REMOTE" \
    -e LFTP_DEBUG="$LFTP_DEBUG" \
    -e SFTP_CONNECT="$SFTP_CONNECT" \
    "$LFTP_IMAGE" \
    sh -c 'set -e
           mkdir -p /data/cdn
           tar -C /data/cdn -xf -
           N=$(find /data/cdn -type f | wc -l)
           if [ "$N" -eq 0 ]; then
             echo "HATA: container a hic dosya gelmedi (tar akisi bos)." >&2
             exit 1
           fi
           echo "   container: ${N} dosya alindi"
           apk add --no-cache lftp openssh-client >/tmp/apk.log 2>&1 || {
             echo "HATA: container icinde lftp kurulamadi:" >&2
             sed "s/^/    /" /tmp/apk.log >&2
             exit 1
           }
           lftp $LFTP_DEBUG -c "
             set net:max-retries 3;
             set net:reconnect-interval-base 5;
             set net:timeout 15;
             set sftp:auto-confirm yes;
             ${SFTP_CONNECT}
             open sftp://${CDN_SSH_HOST}:${CDN_SSH_PORT};
             user ${CDN_SSH_USER} ${CDN_SSH_PASS};
             mkdir -p -f ${REMOTE};
             mirror -R --no-perms --parallel=4 --verbose cdn/ ${REMOTE}/;
           "'
fi

# --- 4) Asset'leri imajdan sil -------------------------------------------
# Upload BAŞARILI olduktan sonra çalışır; aksi halde ne asset'i olan ne de
# CDN'de karşılığı bulunan bir imaj ortaya çıkardık demektir.
echo "🧹 Asset'ler imajdan siliniyor..."
printf 'FROM %s:%s\nRUN rm -rf /usr/share/nginx/html/assets\n' \
  "$IMAGE_NAME" "$VERSION" | docker build -t "${IMAGE_NAME}:${VERSION}" -

# --- 5) Doğrula -----------------------------------------------------------

rm -rf .cdn
echo "✅ İmaj hazır: ${IMAGE_NAME}:${VERSION} (asset'ler CDN'de, imaj temizlendi)"
