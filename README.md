# Tezgah AR (iOS)

iPhone'da canlı AR ile müşterinin kendi mutfak tezgahına taş giydiren white-label uygulama:
köşelere dokunarak tezgahı çiz → taş seç → ölçü (m², kenarlar) → tahmini fiyat → WhatsApp'tan teklif;
fotoğraf / video kaydet ve paylaş.

SwiftUI + ARKit + RealityKit, minimum iOS 17. Ağ çağrısı yok, API anahtarı yok.

> **Önemli:** `Resources/Brand/BrandConfig.json` içindeki `whatsapp_number` = `900000000000` bir
> **yer tutucudur**. Gerçek numarayı (ülke kodu ile, sadece rakam, ör. `905xxxxxxxxx`) siz girin. Yer tutucu
> numarayla "WhatsApp'tan Teklif Al" butonu WhatsApp'ı açmaz, uyarı gösterir. Varsayılan m² fiyatı (8350 TRY)
> da yer tutucudur.

## Gereksinimler

- Mac + **Xcode 16 veya üstü** (iOS 17+ SDK)
- [Homebrew](https://brew.sh)
- iPhone, iOS 17+ (iPhone XS/XR ve sonrası). LiDAR'lı modellerde (12 Pro ve sonrası Pro modeller) ölçü daha hassastır;
  LiDAR yoksa ölçüler "yaklaşık" olarak işaretlenir.
- Ücretsiz Apple ID yeterli (Personal Team). Simülatörde AR çalışmaz (uygulama "Bu cihaz AR desteklemiyor" der).

## Mac'te derleme (adım adım)

> **Her `git pull` sonrası `xcodegen` şart.** Xcode projesi (`TezgahAR.xcodeproj`) git'te değildir, `project.yml`'den
> üretilir. `xcodegen` çalıştırılmazsa yeni eklenen Swift dosyaları derlemeye **girmez** ve telefona eski sürüm kurulur.
> En kolayı her seferinde tek komut: **`bash tools/update.sh`** (git pull + modeller + xcodegen).
> Telefondaki sürümü görmek için: üst rozete 2 sn basın (teşhis modu) → ilk satır `sürüm <commit>`;
> bu, `git rev-parse --short HEAD` ile aynı olmalı (`?` = sürüm yazılamadı, `+` = kaydedilmemiş değişiklikle derlendi).

1. XcodeGen'i kur (bir kez):
   ```sh
   brew install xcodegen
   ```
2. Takım (Team) ayarı (bir kez): `xcodegen` her çalıştığında Xcode'da seçilen Team silinir; bu yüzden Team ID dosyada durur:
   ```sh
   cd tezgah-ar-ios
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```
   `Config/Local.xcconfig` içinde `DEVELOPMENT_TEAM = XXXXXXXXXX` yerine kendi Team ID'nizi yazın (10 karakter).
   Team ID nerede: Xcode > Settings > Accounts > Apple ID > takım listesi; ya da developer.apple.com/account >
   Membership details. Ücretsiz Personal Team için: bir kez Xcode'da Signing & Capabilities'te Team'i seçin, sonra
   hedefin Build Settings'inde "Development Team" satırındaki kimliği kopyalayın. Dosya git'e girmez.
3. Kodu güncelle + modelleri indir + projeyi üret (**her güncellemede bu tek komut**):
   ```sh
   bash tools/update.sh
   ```
   Yaptığı: `git pull --ff-only` → `bash tools/fetch_models.sh` → `xcodegen`.
   `fetch_models.sh` SAM 2.1 Tiny Core ML modellerini (Hugging Face `apple/coreml-sam2.1-tiny`, Apache-2.0, ~80 MB)
   `Resources/ML/` altına indirir ve doğrular; zaten varsa atlar. Modeller git'e girmez.
   **Modeller zorunludur:** indirilmeden proje derlenmez ("Build input file cannot be found: …mlpackage" hatası).
   İlk klonlamada (henüz pull gerekmiyorsa) aynı komut çalışır; ya da elle `bash tools/fetch_models.sh && xcodegen`.
   `TezgahAR.xcodeproj` ve `Config/Info.plist` oluşur (ikisi de git'e girmez).
4. Projeyi aç:
   ```sh
   open TezgahAR.xcodeproj
   ```
5. Sol listede **TezgahAR** projesi → **TezgahAR** hedefi → **Signing & Capabilities**:
   - "Automatically manage signing" açık,
   - **Team**: 2. adımdaki `Local.xcconfig` doluysa otomatik gelir. Değilse Apple ID'nizle gelen **Personal Team**'i
     seçin (yoksa Xcode > Settings > Accounts'tan Apple ID ekleyin) — ama bir sonraki `xcodegen`'de silinir.
   - Bundle Identifier `com.CHANGEME.tezgahar` ise "başka biri kullanıyor" hatası alabilirsiniz:
     `Config/Brand.xcconfig` içinde `BRAND_BUNDLE_ID`'yi kendinize özgü yapın (ör. `com.adiniz.tezgahar`), sonra `xcodegen`.
6. iPhone'u kabloyla Mac'e bağlayın, iPhone'da "Bu bilgisayara güven" deyin.
7. iPhone'da **Geliştirici Modu**'nu açın: Ayarlar > Gizlilik ve Güvenlik > Geliştirici Modu > Aç
   (telefon yeniden başlar; açılışta "Aç"ı onaylayın). Menü görünmüyorsa önce iPhone Xcode'a bir kez bağlanmış olmalı.
8. Xcode'da üstteki cihaz menüsünden iPhone'unuzu seçin → **Run** (▶︎ / ⌘R).
9. İlk kurulumda iPhone "güvenilmeyen geliştirici" der: Ayarlar > Genel > VPN ve Aygıt Yönetimi >
   (Apple ID'niz) > **Güven**. Sonra uygulamayı tekrar açın.
10. Uygulamada üst rozete 2 sn basın: teşhis modunun ilk satırındaki `sürüm` değeri son commit ile aynı mı bakın.

Personal Team ile kurulan uygulama 7 gün çalışır; sonra Xcode'dan tekrar Run yeterlidir.

İlk derlemede kontrol edilecekler için: [`docs/TODO_MAC.md`](docs/TODO_MAC.md).

## Testler

Çekirdek mantık (`Packages/TezgahCore`: çokgen/ear-clipping, ölçü, fiyat, JSON modelleri, WhatsApp mesajı,
yüzey filtresi, tek dokunuşla seçimin maske/kontur/koordinat/ışın matematiği)
saf Swift'tir, Mac'te doğrudan test edilir:

```sh
cd Packages/TezgahCore
swift test
```

Xcode'da: şema **TezgahAR** → hedef olarak bir iOS simülatörü seçin → **Product > Test** (⌘U)
(`TezgahARCoreTests` hedefi aynı test dosyalarını çalıştırır).

### Cihaz testi videoları

- Videoyu **iOS Denetim Merkezi'ndeki ekran kaydıyla** çekin (Ayarlar > Denetim Merkezi > Ekran Kaydı ekleyin;
  sağ üstten aşağı çekip ⏺). Uygulamanın kendi "Video" butonu kayıtta tüm kontrolleri ve teşhis yazısını gizler.
- Çekimden önce teşhis modunu açın (üst rozete 2 sn bas): ilk satır derlenen commit'i, sonra kamera / zemin / tezgah
  yüksekliklerini ve her dokunuşun hangi adımda kabul ya da reddedildiğini gösterir.

Windows'ta (Mac olmadan) yapılabilen statik kontroller:

```sh
python -I tools/static_check.py
```

## Klasör yapısı

```
project.yml                 XcodeGen tanımı (uygulama + test hedefi, Info.plist anahtarları)
Config/Brand.xcconfig       bundle id, görünen ad, sürüm (firma başına)
Config/Local.xcconfig       (git'e girmez) Team ID; şablon Config/Local.xcconfig.example
Packages/TezgahCore/        saf mantık (Swift Package) + XCTest testleri
TezgahAR/                   uygulama: App/, AR/, Brand/, Catalog/, Capture/, Flow/, Views/, Support/Strings.swift
Resources/Brand/            BrandConfig.json + logo.png            (klasör referansı → bundle'da "Brand/")
Resources/Catalog/          catalog.json + Textures/*.jpg          (klasör referansı → bundle'da "Catalog/")
Resources/Assets.xcassets   AppIcon (tek 1024 px) + AccentColor
Resources/ML/               SAM 2.1 Tiny .mlpackage'ları (git'e girmez; tools/fetch_models.sh indirir)
tools/                      update.sh (pull + modeller + xcodegen), fetch_models.sh, demo katalog / yer tutucu
                            görsel üretimi, statik kontrol (Python)
docs/                       TODO_MAC.md (Mac'te doğrulanacaklar), IOS_LOG.md (geliştirme günlüğü)
```

## Yeni firma ekleme (white-label)

Kodda firma adı, numara, renk ya da fiyat yoktur; hepsi aşağıdaki dosyalardadır.

1. **`Resources/Brand/BrandConfig.json`**
   ```json
   {
     "company_name": "Firma Adı",
     "logo": "logo.png",
     "primary_color": "#9C6B43",
     "whatsapp_number": "905xxxxxxxxx",
     "currency": "TRY",
     "default_price_per_m2": 8350
   }
   ```
   - `primary_color`: vurgu rengi (butonlar, seçili taş, işaretçiler), `#RRGGBB`.
   - `whatsapp_number`: ülke kodu + numara, sadece rakam (`+`, boşluk olsa da temizlenir).
   - `currency`: ISO 4217 kodu (`TRY` → "TL" yazılır, diğerleri kodla: "EUR").
   - `default_price_per_m2`: kendi fiyatı olmayan taşlar için m² fiyatı.
2. **Logo**: `Resources/Brand/logo.png` (kare, şeffaf arka plan önerilir; adı `logo` alanıyla aynı olmalı).
3. **Katalog**: `Resources/Catalog/catalog.json` + dokular `Resources/Catalog/Textures/`:
   ```json
   {
     "items": [
       {
         "id": "marka-kod",
         "brand": "Marka",
         "name": "Renk Adı",
         "code": "1234",
         "material": "kuvars",
         "texture": "marka-kod.jpg",
         "texture_size_cm": 60,
         "price_per_m2": 9100
       }
     ]
   }
   ```
   - `texture_size_cm`: doku görselinin gerçekte kaç cm'lik alanı gösterdiği (varsayılan 60). Desen çok büyük/küçük
     görünüyorsa bunu değiştirin.
   - `code`, `material`, `texture_size_cm`, `price_per_m2` isteğe bağlıdır. `code` sayı da olabilir (`1234`);
     `price_per_m2` / `texture_size_cm` tırnaklı sayı da olabilir (`"9100"`).
   - Hatalı bir ürün (eksik `id`/`brand`/`name`/`texture`, yanlış tip, tekrarlanan `id`, dokusu olmayan) atlanır ve
     Console'da (kategori "Catalog") yazılır; diğer ürünler görünür. Hiç geçerli ürün yoksa uygulama hata ekranı gösterir.
   - Doku: kare, dikişsiz (tekrarlanabilir) JPEG, en az ~1000 px önerilir; logo/yazı olmamalı.
   - İsteğe bağlı (v5): `"finish": "polished" | "honed" | "leather"` (cilalı / mat / deri: parlaklık; bilinmeyen değer
     yok sayılır, ürün düşmez) ve `"normal_texture": "<dosya>"` (okunur ama bu sürümde çizimde kullanılmaz).

   **Katalog kalitesi (görüntü kalitesini en çok bu belirler).** Demo dokular ürün kartı fotoğrafı: 473–1012 px /
   60 cm = 0,8–1,7 px/mm. Telefon 30–50 cm'den bakınca ekranda ≈2–3 px/mm gerekir; düşük çözünürlükte taş yakında
   bulanık, uzakta tekrar deseni belirgin olur. Firmanın getirmesi önerilen: gerçek levha taraması/fotoğrafı,
   ≥4096 px (en çok 4096; uygulama mipmap üretir), en az 120 cm kenarı kapsayan (`texture_size_cm` = gerçek kenar),
   dikişsiz ya da aynalanabilir, düz ve gölgesiz ışıkta, renk düzeltilmiş (sRGB), parlama/yansıma içermeyen.
4. **`Config/Brand.xcconfig`**: `BRAND_BUNDLE_ID` (firmaya özgü, ör. `com.firma.tezgahar`) ve
   `PRODUCT_DISPLAY_NAME` (ana ekranda görünen ad).
5. **Uygulama ikonu**: `Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png` (1024×1024, şeffaflık yok).
   İsterseniz `AccentColor.colorset` rengini de `primary_color` ile aynı yapın.
6. `xcodegen` → Xcode'da Run.

Demo verisini yeniden üretmek için (Flutter projesindeki demo kataloğundan):

```sh
python -I tools/make_demo_catalog.py [--source <tezgah-app>/scripts/catalog]
python -I tools/make_brand_placeholders.py     # logo, AppIcon ve AccentColor yer tutucuları (BrandConfig'ten)
```

> Demo dokuları ilgili markalara aittir. Repo herkese açık yapılacaksa `Resources/Catalog/Textures/` içeriği
> çıkarılmalı / değiştirilmelidir.

## Kullanım akışı

1. Açılışta AR rehberi: telefonu tezgahın üstünde yavaşça gezdirin. Ardından bir kez "Tezgahın tamamını görmek için
   bir adım geri çekil" ipucu çıkar (AR'da 0,5x yok: ARKit dünya takibi yalnız geniş açı kamerayı kullanır).
2. Tezgahın köşelerine sırayla dokunun (L / U şekiller dahil, sınırsız nokta). "Geri al", "Sıfırla", "Bitti" (≥3 nokta).
   Ya da (modeller varsa) **"Tek dokunuşla seç"** → tezgahın üstüne bir kez dokunun: tezgah algılanır, maske kısa
   süre görünür, köşeler önerilir (düzenlenebilir; sonra "Bitti"). Algılanamazsa köşeleri elle işaretleyin.
   v5: tek seçim yalnız o karede görünen kısmı bulur. Tezgahın görünmeyen kısmı için telefonu kaydırıp tekrar "Seç":
   seçimler birleşir ("Geri al" birleşimi geri alır). Köşe işaretini sürükleyerek düzeltebilirsiniz. Seçilen
   bölgedeki boşluklar (maskede tezgah olmayan yerler: lavabo, ocak, eşya olabilir) taş dışında kalır; uygulama
   lavabo/ocak **tanımaz**, sadece maskedeki boşluğu kullanır. Eksik kalan açıklık için **"Hariç tut"**: köşelerine
   dokunup "Deliği kapat" (kırmızı). Fiyat dış çerçevenin alanıyla hesaplanır (delikler düşülmez).
3. "Bitti": taş köşelerin ortanca yüksekliğindeki tek yatay düzleme oturur (+2 mm), kenar bandı yok
   (`AppConfig.frontBandEnabled`, varsayılan kapalı). Doku taşın en uzun kenarına hizalı, aynalı tekrar (dikiş yok).
4. Alttaki çekmecede taş şeridi + fiyat kartı + düğmeler. Çekmeceyi aşağı kaydırınca / tutamağa dokununca tek satıra
   iner (taş, alan · fiyat, fotoğraf, WhatsApp); yukarı kaydırınca açılır. Küçük ekranlarda (iPhone 11, 12-15, SE,
   mini) kompakt düzen: ince üst çubuk, 44 pt simge düğmeler.
5. Alan, kenarlar ve tahmini fiyat kartta; kenar uzunlukları kenarların üstünde.
6. **"Fotoğraf" = Gerçekçi fotoğraf:** o anki kamera karesine (mümkünse yüksek çözünürlüklü) taş dokusu perspektifle
   yerleştirilir, gerçek tezgahın gölgesi/ışık geçişi ve büyük parlamaları taşa aktarılır, kamera greni eklenir;
   modeller varsa tezgahtaki eşyalar taşın önünde kalır. Sonuç ekranı: önce/sonra kaydırıcı, "Kaydet" (Fotoğraflar)
   ve "Paylaş" (WhatsApp vb.). Oluşturulamazsa (tezgah kadrajda değil / kameranın arkasında) eski ekran fotoğrafı
   kaydedilir ve nedeni yazılır. "WhatsApp'tan Teklif Al", "Video" (ekran kaydı, mikrofon kapalı; kayıtta sadece
   küçük durdur butonu görünür) aynı.

## Bilinen sınırlar

- Simülatörde AR yok; test için gerçek iPhone gerekir.
- Occlusion sadece LiDAR'lı cihazlarda: tezgah üstündeki eşyalar taşın önünde görünür (taş yüzeyden ~8 mm yukarıda).
  LiDAR'sız cihazda eşyaların üstüne de taş çizilir; eller/insanlar destekleyen cihazlarda (A12+) yine öndedir.
- Yüzey filtresi: zemin/koltuk/tavan gibi sınıflanan yüzeylere ya da zeminden 0,80–1,00 m dışındaki yüksekliklere
  dokununca köşe konmaz, kısa ipucu çıkar (`AppConfig.surfaceFilterEnabled` ile kapatılabilir). Zemin henüz
  görülmediyse köşe yalnızca telefonun 0,15–0,90 m altındaysa kabul edilir (zemine köşe konmasın).
  Yemek masası/sehpa gibi "masa" sınıflı yüzeyler tezgah yüksekliği sanılmaz.
- LiDAR'sız cihazlarda ölçüler yaklaşıktır (uygulamada ve WhatsApp mesajında "yaklaşık" yazar);
  kesin ölçü için keşif gerekir.
- Tezgah yatay ve tek düzlem kabul edilir (köşelerin ortanca yüksekliği). Eğimli/çok seviyeli yüzeyler desteklenmez.
- Kenar bandı varsayılan kapalı. Açılırsa (`AppConfig.frontBandEnabled = true`) "Bitti" anında kameraya bakan tüm
  kenarlara eklenir (tezgah ortasındaki seçimde kalın levha gibi görünür; kenar bazında seçim ileride).
- Gerçekçi fotoğraf 2D birleştirmedir: LiDAR'sız da çalışır; tezgahtaki eşyaları yalnız tek dokunuş modeli varsa
  ayırır (yoksa taş eşyaların da üstüne çizilir); ışık aktarımı parametreleri `AppConfig.photo*` / `shadingSettings`.
- Video kaydı ReplayKit ile ekranın tamamını kaydeder (durdur butonu dahil). İlk kullanımda iOS izin sorar.
- Uygulama arka plana alınırsa kayıt durdurulup kaydedilmeye çalışılır.
- Dokular aynalı tekrar eder (mirrorRepeat; dikiş çizgisi yok, simetri fark edilebilir); çok küçük kaynak görsellerde
  (≈500 px) tekrar deseni belirgin olabilir. En iyi sonuç için firma dikişsiz (seamless) ve büyük doku vermeli.
- Kapsam teşhisi (v5): teşhis modunda "Maske" (ham maske), "Kontur" (sadeleşmiş kontur + nokta sayısı), "Poligon"
  (son çokgenin canlı izdüşümü) ve "Oklüzyon kapalı" (yalnız teşhis; teşhis kapanınca geri açılır). Ayrıntı ve cihaz
  adımları: `docs/REALISM_DIAGNOSIS.md`.
- Taş hâlâ gerçek tezgahın üstüne çizilen ayrı bir yüzeydir (RealityKit PBR, ışık RealityKit ortam ışığından);
  gerçek gölge/yansıma aktarımı yalnız gerçekçi fotoğrafta. Kamera görüntüsü üzerinde canlı ışık aktarımı
  (Metal compositing) tasarım aşamasında, uygulanmadı.
- Tek dokunuşla seçim (SAM) ilk kullanımda model yükleme nedeniyle birkaç saniye sürebilir; tek düzlem (dokunulan
  yüksekliğindeki yatay düzlem) varsayar; köşe önerisi her zaman elle düzeltilebilir, manuel çizim her zaman kullanılabilir.
- Windows'ta yazıldı; ilk Mac derlemesinde doğrulanacak noktalar `docs/TODO_MAC.md`'de.
