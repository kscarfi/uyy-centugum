<img src="Resources/icon-1024.png" width="160" alt="Uyy Çentuğum! simgesi">

# Uyy Çentuğum!

*A notch utility for macOS: clipboard history, music, quick controls, Claude limits, calendar and a file shelf. The app is available in Turkish and English.*

Mac'inin çentiğini işe yarar hale getiren bir macOS uygulaması. İmleci çentiğin üstüne götür, panel açılsın: pano geçmişi, müzik, hızlı ayarlar, Claude limitleri, takvim ve kısayolların tek yerde. Çentiği olmayan harici monitörlerde de aynı noktadan açılır.

## Neler var?

| Sekme | Ne yapar? |
| --- | --- |
| **Pano** | Kopyaladığın metin ve görselleri saklar. Arama, türe ya da uygulamaya göre süzme, sabitleme ve geri alma var. ⌃⌥V'den sonra 1-9 yapıştırır, sağ tık yazıyı dönüştürür. |
| **Müzik** | Çalan parçayı gösterir ve kontrol eder. |
| **Kontroller** | Her monitör için ayrı parlaklık, ses, Wi-Fi, Bluetooth, koyu mod, Night Shift, uyanık tutma, mikrofon, ekran görüntüsü, ekran kaydı, ayna, renk seçme, kilit ve aygıt pilleri. |
| **Claude** | 5 saatlik ve haftalık kullanım limitleri, hızlı soru, yeni Code oturumu, son oturumlara dönüş. |
| **Bugün** | Takvim, toplantıya katılma ve zamanlayıcı. |
| **Raf** | Dosyaları geçici olarak bırakabileceğin alan, son indirilenler ve AirDrop. Dosyayı çentiğe sürükleyince Raf, AirDrop ya da Claude'u seçersin. |

### Alt şerit

Dock gibi çalışır. Uygulamaları sürükleyip ekle, yerini değiştir, dışarı sürükleyip çıkar. Chrome sekmelerini ve WhatsApp Web sohbetlerini de sabitleyebilirsin.

Birden fazla şerit açabilirsin, örneğin İş ve Kişisel. Şeridin üstünde iki parmakla yana kaydırınca aralarında geçersin.

### Arama

⌃⌥F ile açılır. Uygulama, sekme, pano, not, dosya ve emoji bulur, sık seçtiklerini üste çıkarır.

| Yaz | Sonuç |
| --- | --- |
| `1250 * 1,20` | 1.500 |
| `%18 / 4500` | 810 (4500'ün %18'i) |
| `5 mil km` | 8,0467 km |
| `kalp` | ❤️ |
| `kapat Slack` | Slack'i kapatır |
| `hepsini kapat` | Açık uygulamaları kapatır. Kaydedilmemiş iş varsa uygulama yine sorar. |

Dosyada ⌘↩ Finder'da gösterir.

### Çentikte haberler

Monitör, fare, klavye, kulaklık ya da disk bağlanınca ve ayrılınca, internet kesilince ve Claude limiti %80'e gelince çentikte kısa bir yazı belirir. Hepsi **Ayarlar > Bildirimler**'den ayrı ayrı kapanır.

### Çentik üzerinde kaydırma

- İki parmakla kaydırma: ses
- ⌥ ile kaydırma: parlaklık

## Kısayollar

| Kısayol | İşlev |
| --- | --- |
| ⌃⌥N | Paneli aç veya kapat |
| ⌃⌥V | Pano geçmişi, ardından 1-9 yapıştırır |
| ⌃⌥F | Arama |
| ⌃⌥K | Hızlı not |
| ⌃⌥C | Seçili metni Claude ile düzelt, çevir veya kısalt |
| ⌃⌥S | Sıralı yapıştırma |
| ⌃⌥ + oklar | Pencereyi yerleştir |
| ⌃⌥⌘ + ← / → | Pencereyi başka ekrana taşı |

## Kurulum

**Gereksinimler:** macOS 14 veya üzeri, Apple Silicon (M serisi) Mac.

1. DMG dosyasını [Sürümler](https://github.com/kscarfi/uyy-centugum/releases) sayfasından indirip aç.
2. Uygulamayı **Uygulamalar** klasörüne sürükle.
3. Uygulamayı çalıştır.

Uygulama Apple Developer ID ile imzalanmadı. Bu yüzden macOS ilk açılışta engelleyebilir. Kaynağa güveniyorsan **Sistem Ayarları > Gizlilik ve Güvenlik** bölümünden açılmasına izin verebilirsin.

**Güncelleme:** 2.3'ten itibaren uygulama içinden güncellenir. 2.7'den itibaren yeni sürüm çıkınca çentikte güncellemek isteyip istemediğin sorulur. Sonraki güncellemelerde eski sürüm saklanır, **Ayarlar > Genel**'den geri dönebilirsin. Bunun için uygulama birkaç saatte bir GitHub'a bakar, **Ayarlar > Genel**'den kapatabilirsin.

2.2 veya öncesinden geçerken bir kez elle kurman gerekir: **Ayarlar > Genel > Çentuğum'dan Çık** ile uygulamayı kapat, yeni sürümü Uygulamalar'a sürükleyip **Değiştir**'i seç. Verilerin korunur.

## Kaynaktan derleme

Apple Silicon bir Mac'te Xcode Command Line Tools kuruluyken:

```bash
git clone https://github.com/kscarfi/uyy-centugum.git
cd uyy-centugum
./build.sh        # build/Uyy Çentuğum!.app
./build.sh dmg    # ayrıca kurulum DMG'si
```

## İzinler ve isteğe bağlı özellikler

- **Erişilebilirlik:** Pencere yerleştirme, sıralı yapıştırma ve seçili metni Claude'a gönderme için gerekir. 2.6'ya geçerken bir kez yenilemen gerekir, sonraki sürümlerde korunması beklenir. İzin yine kaybolursa paneldeki **İzni yenile** düğmesi eski kaydı siler, sen yalnızca yeniden açarsın.
- **Kamera:** Yalnızca Ayna için. Görüntü kaydedilmez.
- **Ekran Kaydı:** Yalnızca ekran kaydı için.
- **İndirilenler:** Son inen dosyaları Raf'ta göstermek için. İlk kez açtığında sorulur.
- **Claude limitleri:** Mac'inde Claude Code (`claude` komutu) kurulu olmalı. Claude sekmesinden bir kez giriş yapman gerekir.
- **Claude Code bildirimleri:** Varsayılan olarak kapalıdır. Yardımcılar'dan açarsan `~/.claude/settings.json` dosyası yedeklenir ve içine üç hook eklenir.
- **Hover ile sekme geçişi:** Varsayılan olarak açıktır. **Ayarlar > Etkileşim**'den kapatabilirsin.

## Bilinen sınırlar

- WhatsApp grupları sabitlenemez, yalnızca telefon numarasıyla açılan sohbetler sabitlenebilir.
- 2.3 ile gelen bazı özellikler günlük kullanımda henüz yeterince denenmedi.

## Sürüm

Güncel sürüm: **2.7**

Emoji adları [Unicode CLDR](Licenses/unicode-cldr.txt) verisinden gelir.

---

Bu proje bağımsızdır. Apple, Anthropic, Google veya WhatsApp ile bağlantısı yoktur.
