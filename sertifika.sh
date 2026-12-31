#!/bin/bash
# Uyy Çentuğum! için imza sertifikası üretir ve GitHub'a eklemen için panoya koyar.
# Bilgisayarında hiçbir şey bırakmaz: anahtar geçici klasörde oluşur, sonunda silinir.
# "--dosya <yol>" verilirse panoya koymak yerine dosyaya yazar (otomatik testler için).
set -euo pipefail
D=$(mktemp -d); trap 'rm -rf "${D:?}"' EXIT
umask 077
cat > "$D/ayar.cnf" <<'C'
[req]
distinguished_name = ad
x509_extensions = imza
prompt = no
[ad]
CN = Uyy Centugum
[imza]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
C
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 7300 -config "$D/ayar.cnf" -keyout "$D/k.pem" -out "$D/c.pem" 2> /dev/null
/usr/bin/openssl pkcs12 -export -inkey "$D/k.pem" -in "$D/c.pem" -name "Uyy Centugum" -out "$D/s.p12" -passout pass:centik
base64 -i "$D/s.p12" | tr -d '\n' > "$D/s.txt"
if [[ "${1:-}" == --dosya ]]; then cp "$D/s.txt" "$2"; exit 0; fi

# Gizli olarak işaretlenir ki pano geçmişi tutan uygulamalar kaydetmesin.
/usr/bin/osascript -l JavaScript - "$D/s.txt" > /dev/null <<'J'
ObjC.import("AppKit")
function run(a) {
  const s = $.NSString.stringWithContentsOfFileEncodingError(a[0], $.NSUTF8StringEncoding, null), p = $.NSPasteboard.generalPasteboard
  p.clearContents
  p.setStringForType(s, "public.utf8-plain-text")
  p.setStringForType("", "org.nspasteboard.ConcealedType")
}
J
echo "Sertifika panoda. Şimdi GitHub sayfası açılıyor:"
echo "  1. Name kutusuna yaz:  CENTIK_SERTIFIKA"
echo "  2. Secret kutusuna yapıştır (⌘V)"
echo "  3. Add secret düğmesine bas"
open "https://github.com/kscarfi/uyy-centugum/settings/secrets/actions/new"
read -r -p "Ekledikten sonra Enter'a bas, pano temizlenecek. " _
pbcopy < /dev/null
echo "Tamam. Anahtar bilgisayarından silindi."
