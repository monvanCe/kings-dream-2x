# Changelog

Tüm önemli değişiklikler bu dosyada belgelenir.

## [v0.3.5] - 2026-11-26

### ⚙️ Miscellaneous Tasks

- Standardize prestage Jira release notifications
- **release:** 0.3.5 sürüm ve changelog güncellendi
- Add batch release support to Jira notifications

## [v0.3.4] - 2026-11-20

### ⚙️ Miscellaneous Tasks

- Update Jira webhook URLs for prestage, stage, and production environments

## [v0.3.3] - 2026-11-12

### ⚙️ Miscellaneous Tasks

- Fix VITE_BASE to use absolute PUBLIC_PATH and add smoke test for asset integrity

## [v0.3.2] - 2026-11-12

### ⚙️ Miscellaneous Tasks

- Stop uploading launcher bundle to CDN and use relative asset paths
- **release:** 0.3.2 sürüm ve changelog güncellendi
- Update CDN remote path prefix from /uploads to /files/uploads

## [v0.3.0] - 2026-11-06

### 🚀 Features

- Add GlitchTip logger integration and sourcemap upload support
- Expose VERIFY_DOMAIN in GAME_CONFIG for domain verification

### 🐛 Bug Fixes

- Load game and play-ui CDN scripts as ES modules

### 🚜 Refactor

- All dependencies updated

### ⚙️ Miscellaneous Tasks

- Remove UI_VERSION from GAME_CONFIG
- **release:** 0.3.0 sürüm ve changelog güncellendi
- **release:** 0.3.0 sürüm ve changelog güncellendi
- **release:** 0.2.3 sürüm ve changelog güncellendi
- **release:** 0.2.3 sürüm ve changelog güncellendi
- **release:** 0.2.3 sürüm ve changelog güncellendi
- Replace internal GitLab host references with dynamic GIT_PUSH_HOST configuration
- **release:** 0.2.3 sürüm ve changelog güncellendi
- Implement environment markers for accurate Jira notification ranges

## [v0.2.2] - 2026-10-15

### ⚙️ Miscellaneous Tasks

- Update registry address and improve CDN upload logic
- **release:** 0.2.2 sürüm ve changelog güncellendi
- Add Jira notification scripts for CI/CD pipeline integration

## [v0.2.0] - 2026-10-07

### 🚀 Features

- Add revision labels to wrapper service in stack files

### 🐛 Bug Fixes

- Deep merge logic improved
- Adjust permissions for nginx static files and enhance healthcheck logging
- View port bug fixed

### ⚙️ Miscellaneous Tasks

- **release:** 0.2.0 sürüm ve changelog güncellendi
- **release:** 0.2.0 sürüm ve changelog güncellendi
- **release:** 0.2.0 sürüm ve changelog güncellendi
- Migrate from compose files to swarm stacks for prestage and stage environments
- **release:** 0.2.0 sürüm ve changelog güncellendi
- **release:** 0.2.0 sürüm ve changelog güncellendi

## [v0.1.0] - 2026-08-17

### 🚀 Features

- Base url and cdn base url genarating from window location

### 🐛 Bug Fixes

- Remove unnecessary blank line in app.js

### 🚜 Refactor

- Simplify loading animation structure and improve logo responsiveness

### ⚙️ Miscellaneous Tasks

- **release:** 0.0.13 sürüm ve changelog güncellendi
- **release:** 0.0.13 sürüm ve changelog güncellendi

## [v0.0.12] - 2026-08-07

### ⚙️ Miscellaneous Tasks

- Version bump
- **release:** 0.0.12 sürüm ve changelog güncellendi
- Hard coded triple dragon values removed

## [v0.0.11] - 2026-08-07

### 🐛 Bug Fixes

- Increase health check interval in production_stack.yml

## [v0.0.10] - 2026-07-29

### 🐛 Bug Fixes

- Correct VITE_BASE path in build-image.sh
- Correct VITE_BASE path in build-image.sh

### ⚙️ Miscellaneous Tasks

- **release:** 0.0.10 sürüm ve changelog güncellendi
- **release:** 0.0.10 sürüm ve changelog güncellendi
- **release:** 0.0.10 sürüm ve changelog güncellendi
- Update environment configuration for prestage setup
- Clean up main.js by removing unnecessary whitespace
- Update CI configuration and add changelog management scripts

## [v0.0.9] - 2026-07-28

### 🐛 Bug Fixes

- Update fetchGameBuildData to use sessionId instead of gameSlug

### ⚙️ Miscellaneous Tasks

- Empty husky
- Update CI configuration and add changelog management scripts

## [v0.0.8] - 2026-07-28

### 🐛 Bug Fixes

- Update tag versioning logic and environment variables
- Test commit
- Test commit

### ⚙️ Miscellaneous Tasks

- Add git-cliff configuration and update version tagging script
- Git cfill implementation

## [v0.0.4] - 2026-07-20

### 🐛 Bug Fixes

- GameId

<!--
  Asagisi, conventional commit'lere gecilmeden onceki changesets kayitlaridir.
  Yeni release'ler dosyanin EN USTUNE eklenir; bu bolum oldugu gibi kalir.
-->

## [v0.0.7]

- ci update

## [v0.0.6]

- cdci stage update

## [v0.0.5]

- ci update

## [v0.0.3]

- cdci update

## [v0.0.2]

- initial patch
