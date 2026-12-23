# Verdaccio adresi. CI --build-arg ile geciyor; "docker build" HOST
# daemon'inda kostugu icin overlay'deki "verdaccio" adi burada COZULMEZ,
# host'un publish ettigi port kullanilir. Default de Verdaccio: hicbir
# kosulda public npm'e dusulmez.
ARG NPM_REGISTRY=http://10.10.0.70:4873

FROM node:22-alpine AS builder
WORKDIR /app

# FROM oncesi global ARG'i stage icinde kullanmak icin yeniden bildirmek sart.
ARG NPM_REGISTRY
ENV NPM_CONFIG_REGISTRY=${NPM_REGISTRY}

COPY package.json package-lock.json ./

# --registry CLI flag'i env variable'i da .npmrc'yi de ezer - npm'in config
# zincirinde en ustte o var, boylece hangi registry'den cekildigi kesin.
RUN npm ci --registry=${NPM_CONFIG_REGISTRY}

COPY . .
ARG VITE_BASE="/play/"
ENV VITE_BASE=${VITE_BASE}
RUN echo "============== VITE_BASE DEĞERİ: $VITE_BASE =============="
# Surum (git tag'i): logger release olarak gonderir, source map de bu release'e yuklenir.
ARG APP_VERSION=""
ENV VITE_APP_VERSION=${APP_VERSION}
RUN npx vite build --base "$VITE_BASE"

# SOURCE MAP: vite "hidden" map uretiyor (index.js'e referans yok). Debug id'yi
# JS'e ve map'e yaz, sonra map'leri dist'ten AYIR: final imaja hic girmezler.
# Yukleme ayri adimda: _deployment/upload-sourcemaps.sh ("sourcemaps" asamasini cikarir).
# inject basarisiz olsa da build durmaz (sadece stack trace okunmaz olur).
ARG SENTRY_CLI_VERSION=2.58.6
RUN (npx --yes "@sentry/cli@${SENTRY_CLI_VERSION}" sourcemaps inject dist \
      || echo "[sourcemaps] UYARI: debug id yazilamadi") \
 && mkdir -p /app/sourcemaps \
 && cd dist && find . \( -name '*.js' -o -name '*.map' \) | tar -cf - -T - | tar -C /app/sourcemaps -xf - \
 && find . -name '*.map' -delete

# Sadece map + js; yalnizca upload-sourcemaps.sh "--target sourcemaps" ile kullanir.
FROM scratch AS sourcemaps
COPY --from=builder /app/sourcemaps /

FROM nginx:alpine

# healthcheck için: nginx:alpine'da wget/curl garanti değil, açıkça kuruyoruz.
RUN apk add --no-cache curl

COPY --from=builder /app/dist /usr/share/nginx/html

# IZINLERI NORMALLESTIR — 403 "Permission denied" icin.
# Vite, public/ altindaki varliklari bundle'lamaz; fs.copyFile ile dist'e
# kopyalar ve KAYNAK DOSYANIN IZNINI KORUR. Runner'in umask'i 077 ise taze
# klonlanan dosyalar 600 olur, build context'ine oyle girer ve imajda da 600
# kalir; nginx worker'i (user: nginx) onlari okuyamaz -> 403.
# Bundle'lanan JS/CSS yeni yazildigi icin 644 cikar ve sorunsuz calisir, bu
# yuzden hata yalnizca public/ varliklarinda gorulur ve kolayca gozden kacar.
# a+rX: dosyalara okuma, SADECE dizinlere calistirma (buyuk X).
RUN chmod -R a+rX /usr/share/nginx/html
COPY _deployment/nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]

