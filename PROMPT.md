# openTO66'ya gerçek araç görsellerini ekleme

**Nasıl kullanılır:** openTO66 reposunu indirin. Bu klasörü repo klasörünün **dışında** bir yere çıkarın. Repo klasöründe çalışan bir kodlama asistanına aşağıdaki metni, bu klasörün yolunu yazarak verin.

**Paylaşmayın:** Görseller araç üreticisine aittir. Bu zip'i, içindekileri veya bunlarla değiştirilmiş kodu herkese açık bir repoya, foruma ya da konuya yüklemeyin; yalnızca kendi kullanımınız içindir.

## İçindekiler

| Klasör | İçerik |
|---|---|
| `assets/cars/` | 14 duran görsel, saydam PNG (telefon widget'ı) |
| `assets/car360/suv/<renk>/` | 7 renk × 98 kare: tam tur, kapı, bagaj, şarj |
| `assets/car360/sedan/<renk>/` | 7 renk × 51 kare: tam tur, kapı, bagaj, şarj |
| `ios/.../Cars/`, `wear/.../drawable-nodpi/` | Saat görselleri, 14'er adet |
| `lib/src/widgets/car_stage.dart` | Kareleri oynatan hazır sahne kodu |
| `test/ui/car_stage_test.dart` | Bu sahnenin testleri |

SUV: `gri` `siyah` `beyaz` `lacivert` `kirmizi` `yesil` `bej`
Sedan: `gri` `siyah` `beyaz` `lacivert` `mavi` `yesil` `adacayi`

Kare adları: `s00…` tam tur (SUV 71 kare, sedan 24 kare), `d01–d08` kapılar, `t01–t11` bagaj, `c01–c08` şarj kapağı ve fiş.

## Prompt

```text
Bu repo openTO66 adlı Flutter uygulaması. Geçici araç çizimlerinin yerine, hazır
verdiğim gerçek araç görsellerini ve 360° animasyonu koymanı istiyorum.

Görsel klasörü: [KLASÖRÜN TAM YOLU]/openTO66-arac-gorselleri

Klasörün düzeni reponunkiyle, dosya adları uygulamadaki renk kimlikleriyle
aynıdır. Görselleri yeniden adlandırma, boyutlandırma veya sıkıştırma.

1. Kopyala. Görsel klasöründeki assets/, ios/, wear/, lib/ ve test/ klasörlerini
   repo köküne, aynı yollara kopyala; var olan dosyaların üstüne yaz. PROMPT.md
   dosyasını kopyalama. Başka hiçbir dosya silinmesin.
   Beklenen sayılar: assets/cars 14 png, assets/car360 altında 1043 webp
   (suv 686, sedan 357), Apple Watch 14 png, Wear OS 14 png.

2. pubspec.yaml. Flutter alt klasörleri taramaz. "assets:" altındaki
   "- assets/cars/" satırından sonra 14 klasörün hepsini tek tek ekle:
   assets/car360/suv/{gri,siyah,beyaz,lacivert,kirmizi,yesil,bej}/
   assets/car360/sedan/{gri,siyah,beyaz,lacivert,mavi,yesil,adacayi}/

3. Yeni CarStage'in iki ek seçeneği var: interactive (parmakla çevirme,
   varsayılan açık) ve intro (açılışta kısa dönüş, varsayılan kapalı). bleed
   varsayılanı 0 yerine 18 oldu. Kullanıldığı yerleri buna göre ayarla:
   - lib/src/ui/splash_screen.dart: interactive: false
   - lib/src/ui/vehicles_screen.dart (araç kartı): bleed: 0, interactive: false
   - lib/src/ui/vehicle_detail_screen.dart (ana sahne): intro: true
   Diğer kullanımlara dokunma.

4. tool/render_cars_test.dart dosyasını ASLA çalıştırma: assets/cars ve saat
   görsellerini eski çizimlerle ezer. Dosyanın başına bunu söyleyen bir yorum
   ekle. lib/src/widgets/car_painter.dart yalnızca bu araç için kalır, silme.

5. Renk kataloğuna (car_catalog.dart), CarArt.swift ve CarArt.kt dosyalarına
   dokunma; kimlikler zaten uyuyor. Sunucu, giriş, Bluetooth ve anahtar kodunda
   hiçbir şeyi değiştirme.

6. Denetle: "dart format lib test", "flutter analyze" ve
   "flutter test -x screenshot". Hepsi geçmelidir. test/ui/car_stage_test.dart
   bütün karelerin yerinde ve pubspec.yaml'da olduğunu denetler. Hata çıkarsa
   nedenini düzelt; testi silerek veya gevşeterek geçirme.

7. Windows'taysan ekran görüntülerini
   "flutter test --update-goldens test/ui/screenshot_test.dart" ile yenile ve
   ana ekran, şarj ve dijital anahtar görüntülerini açıp bak: araç kesilmiş mi,
   boş mu, yazının üstüne biniyor mu?

8. Commit ve push yapma. Bu görseller herkese açık bir repoya konmamalı; uzak
   repo herkese açıksa bunu bana hatırlat.

Bitince şunları yaz: kopyalanan dosya sayıları, değiştirdiğin dosyalar, test
sonuçları ve denemediğin şeyler. Uygulama yaklaşık 40 MB büyüyecek, bu normal.
```
