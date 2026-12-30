# Uyy Çentuğum!

Mac'inin çentiğini işe yarar hale getiren bir macOS uygulaması. İmleci çentiğin üstüne götür, panel açılsın: pano geçmişi, müzik, hızlı ayarlar, Claude limitleri, takvim ve kısayolların tek yerde. Çentiği olmayan harici monitörlerde de aynı noktadan açılır.

## Neler var?

| Sekme | Ne yapar? |
| --- | --- |
| **Pano** | Kopyaladığın metin ve görselleri saklar. Arama, sabitleme ve geri alma var. |
| **Müzik** | Çalan parçayı gösterir ve kontrol eder. |
| **Kontroller** | Her monitör için ayrı parlaklık, ses, Wi-Fi, Bluetooth, koyu mod, Night Shift, uyanık tutma, mikrofon, ekran görüntüsü ve kilit. |
| **Claude** | 5 saatlik ve haftalık kullanım limitleri, hızlı soru, yeni Code oturumu, son oturumlara dönüş. |
| **Bugün** | Takvim, toplantıya katılma ve zamanlayıcı. |
| **Raf** | Dosyaları geçici olarak bırakabileceğin alan ve AirDrop. |

### Alt şerit

Dock gibi çalışır. Uygulamaları sürükleyip ekle, yerini değiştir, dışarı sürükleyip çıkar. Chrome sekmelerini ve WhatsApp Web sohbetlerini de sabitleyebilirsin.

### Çentik üzerinde kaydırma

- İki parmakla kaydırma: ses
- ⌥ ile kaydırma: parlaklık

## Kısayollar

| Kısayol | İşlev |
| --- | --- |
| ⌃⌥F | Arama |
| ⌃⌥K | Hızlı not |
| ⌃⌥C | Seçili metni Claude ile düzelt, çevir veya kısalt |
| ⌃⌥S | Sıralı yapıştırma |
| ⌃⌥ + oklar | Pencereyi yerleştir |
| ⌃⌥⌘ + oklar | Pencereyi başka ekrana taşı |

## Kurulum

1. `Uyy Çentuğum!.dmg` dosyasını aç.
2. Uygulamayı **Uygulamalar** klasörüne sürükle.
3. Uygulamayı çalıştır.

Uygulama Apple Developer ID ile imzalanmadı. Bu yüzden macOS ilk açılışta engelleyebilir. Kaynağa güveniyorsan **Sistem Ayarları > Gizlilik ve Güvenlik** bölümünden açılmasına izin verebilirsin.

**Güncelleme:** Önce **Ayarlar > Genel > Çentuğum'dan Çık** ile uygulamayı kapat. Sonra yeni sürümü Uygulamalar'a sürükleyip **Değiştir**'i seç. Verilerin korunur.

## İzinler ve isteğe bağlı özellikler

- **Erişilebilirlik:** Pencere yerleştirme, sıralı yapıştırma ve seçili metni Claude'a gönderme için gerekir. macOS bu izni her yeni sürümde tekrar isteyebilir.
- **Claude limitleri:** Claude sekmesinden bir kez giriş yapman gerekir.
- **Claude Code bildirimleri:** Varsayılan olarak kapalıdır. Yardımcılar'dan açarsan `~/.claude/settings.json` dosyası yedeklenir ve içine üç hook eklenir.
- **Hover ile sekme geçişi:** Varsayılan olarak açıktır. **Ayarlar > Etkileşim**'den kapatabilirsin.

## Bilinen sınırlar

- WhatsApp grupları sabitlenemez, yalnızca telefon numarasıyla açılan sohbetler sabitlenebilir.
- 2.2 ile gelen bazı özellikler günlük kullanımda henüz yeterince denenmedi.

## Sürüm

Güncel sürüm: **2.2**

---

Bu proje bağımsızdır. Apple, Anthropic, Google veya WhatsApp ile bağlantısı yoktur.
