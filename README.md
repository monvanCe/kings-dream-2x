# Kings Dream — GitHub Pages paketi

Statik dosyalar; sunucu veya `npm` gerekmez. **HTTPS** üzerinden açılır (GitHub Pages yeterli).

## Deploy

1. Repo oluştur, bu klasörün **içeriğini** repo **köküne** push et (`index.html`, `game.js`, `2x/`, `4x/`).
2. GitHub → **Settings → Pages** → Source: `main` / `/ (root)`.
3. Aç: `https://<user>.github.io/<repo>/`  
   Örnek query: `?session=<uuid>&game=kings-dream&language=es`

`.nojekyll` büyük asset ve `2x` gibi klasör adları için gerekli.

## Yollar

| | |
|---|---|
| `data-path="."` | `./2x/assets/...` / `./4x/...` (repo alt yoluyla uyumlu) |
| `data-uipath` | CDN play-ui |
| `GAME_CONFIG.BASE_URL` | `https://pregs.rngengine.com` |
| `DEVICE_SCREEN_SIZE` | `2` → tier `2x`, `4` → `4x` |

`file://` ile çift tıklama çalışmaz; Pages `https` kullanır.

`launcher/` sadece yerel geliştirme; Pages’e atmana gerek yok.