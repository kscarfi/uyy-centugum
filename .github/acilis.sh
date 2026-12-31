#!/bin/bash
# DMG'nin içindeki uygulamayı gerçekten açar. Çökerse ya da ses dalgası oynamazsa hata verir.
set -euo pipefail
D="$(mktemp -d)"; M="$D/m"; mkdir "$M"
hdiutil attach "$1" -nobrowse -readonly -mountpoint "$M" > /dev/null
ditto "$M"/*.app "$D/Deneme.app"; hdiutil detach "$M" > /dev/null || true
"$D/Deneme.app/Contents/MacOS/Centik" --acilis > "$D/o.txt" 2>&1 & P=$!
for _ in $(seq 40); do kill -0 $P 2> /dev/null || break; sleep 1; done
kill $P 2> /dev/null && { echo "::error::Uygulama takıldı."; exit 1; }
C=0; wait $P || C=$?
tail -n 5 "$D/o.txt"
[[ $C == 0 ]] && grep -q '^acilis tamam' "$D/o.txt" || { echo "::error::Uygulama açılışta düzgün çalışmadı (çıkış kodu $C)."; exit 1; }
