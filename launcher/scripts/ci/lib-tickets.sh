#!/bin/sh
# Jira ticket numarasi (SM-###) cikarma yardimcilari. Kaynak olarak alinir:
#   . ./scripts/ci/lib-tickets.sh
#
# Numaralar BRANCH ADINDAN gelir. GitLab merge commit'i branch adini konu
# satirina yaziyor:
#   Merge branch 'fix/SM-284' into 'prestage'
# Bu yuzden bir commit araligindaki TUM commit mesajlarini (konu + govde)
# tariyoruz; merge commit'leri branch adini, squash commit'leri de genellikle
# MR basligini tasidigi icin bu en geniş ve en guvenli yontem.

# ---------------------------------------------------------------------------
# tickets_in_range <range> [path...]
#   Aralikta gecen SM-### numaralarini TEKILLESTIRIP bosluklu liste yazdirir.
#   Hicbiri yoksa hicbir sey yazmaz.
#
#   tickets_in_range "v1.0.0..HEAD"
#   tickets_in_range "v1.0.0..HEAD" packages/games/candyrush packages/engine
tickets_in_range() {
  _tr_range="$1"
  shift

  # sort -u tekillestirir; -V numarayi dogru siralar (SM-9 < SM-10).
  #
  # SONDAKI `|| true` SART. Cagiran taraflar `set -euo pipefail` altinda
  # kosuyor ve ticket BULUNMADIGINDA `grep` 1 dondurur; pipefail bunu
  # pipeline'in cikis koduna tasir, set -e de script'i oldurur. Sonuc:
  # "ticket yok" gibi tamamen normal bir durum, CIKTISI OLMAYAN bir job
  # hatasina donusur (gercek vaka: jira:prestage exit 1, log bos).
  # Ticket yoksa dogru davranis BOS YAZDIRIP 0 donmektir; gondermeme
  # kararini cagiran veriyor.
  if [ "$#" -gt 0 ]; then
    # PATH FILTRESI `git log ... -- <path>` ILE YAPILAMAZ.
    #
    # Ticket numarasi merge commit'inin KONUSUNDA durur ("Merge branch
    # 'bug/SM-304' into 'prestage'"), ama o merge commit'in AGACI cogu zaman
    # ikinci ebeveyniyle AYNIDIR (catisma yok, ek degisiklik yok). Git buna
    # TREESAME der ve path filtresi verildiginde boyle merge'leri eler.
    # --full-history bile elemeyi tam engellemez; olculen gercek vaka:
    #   merge 8e989383  agac a0ff1f3a
    #   ebeveyn2 6e75de16 agac a0ff1f3a   -> ayni -> merge dusuyor
    # Geriye yalnizca icerideki "fix: ..." commit'i kaliyor, onda da SM yok.
    # Sonuc: 40 oyunun 40'inda da "ticket yok". Log temiz, bildirim sifir.
    #
    # DOGRU OLCUM: bir commit'in oyuna DOKUNUP dokunmadigini diff'ten sor.
    # Merge icin diff(ebeveyn1, merge) = o branch'in getirdigi TUM degisiklik;
    # branch oyunun path'lerinden birine dokunduysa ticket o oyuna aittir.
    # Bu, spec'teki "o oyunun deploy'una giren her branch" tanimiyla birebir.
    #
    # Once TEK git cagrisiyla SM iceren commit'ler bulunur (aralik buyuk
    # olabilir, commit basina git calistirmak pahali). Kayitlar \036 ile
    # ayrilir cunku %b cok satirlidir.
    git log --format='%H %s %b%x1e' "$_tr_range" 2>/dev/null \
      | tr '\n' ' ' | tr '\036' '\n' | grep -E '\bSM-[0-9]+\b' \
      | while IFS= read -r _tr_rec; do
          _tr_rec="${_tr_rec# }"
          _tr_commit="${_tr_rec%% *}"
          [ -n "$_tr_commit" ] || continue

          # Bu commit oyunun path'lerine dokunmus mu?
          if git rev-parse -q --verify "${_tr_commit}^1" >/dev/null 2>&1; then
            _tr_hit="$(git diff --name-only "${_tr_commit}^1" "$_tr_commit" \
              -- "$@" 2>/dev/null || true)"
          else
            # Kok commit: ebeveyni yok.
            _tr_hit="$(git show --pretty=format: --name-only "$_tr_commit" \
              -- "$@" 2>/dev/null || true)"
          fi
          [ -n "$_tr_hit" ] || continue

          printf '%s\n' "$_tr_rec" | grep -oE '\bSM-[0-9]+\b' || true
        done \
      | sort -u -V | tr '\n' ' ' | sed 's/ $//' \
      || true
  else
    git log --format='%s%n%b' "$_tr_range" 2>/dev/null \
      | grep -oE '\bSM-[0-9]+\b' | sort -u -V | tr '\n' ' ' | sed 's/ $//' \
      || true
  fi
}

# ---------------------------------------------------------------------------
# tickets_json <bosluklu-liste>
#   "SM-297 SM-301" -> ["SM-297","SM-301"]
#   Bos girdi -> hicbir sey yazmaz (cagiran taraf gondermemeyi secebilsin).
#
# NOT: Numaralar ^SM-[0-9]+$ kalibindan geldigi icin JSON kacisi gerekmiyor;
# tirnak veya ters bolu iceremezler.
tickets_json() {
  [ -n "$1" ] || return 0
  printf '['
  _tj_first=1
  for _tj_t in $1; do
    [ "$_tj_first" = "1" ] || printf ','
    printf '"%s"' "$_tj_t"
    _tj_first=0
  done
  printf ']'
}
