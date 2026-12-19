# Tezgah AR (iOS) — Proje Rehberi

## Ne
White-label ürünün ANA uygulaması: iPhone'da canlı AR ile müşterinin kendi tezgahına taş giydirme → ölçü → fiyat →
WhatsApp teklif; fotoğraf/video paylaşma. Ürün rehberi (öncelikler, white-label kuralları):
`C:\Users\teginov\Desktop\tezgah-app\tezgah-app\CLAUDE.md`. Kardeş projeler SADECE okunur:
`C:\Users\teginov\Desktop\tezgah-app\tezgah-app` (Flutter + demo kataloğu), `...\tezgah-ar-android` (Android prototipi;
fikir/algoritma referansı: ear-clipping, plaka, ölçü/fiyat, WhatsApp).

## Ortam
Windows'ta yazılır, Mac'te derlenir. Burada Swift/Xcode/xcodegen YOK. Kurallar `ios-ajani` tanımında:
Mac'te ilk seferde derlenecek dikkatli kod, sadece güncel+stabil API, emin olunmayan yer `// TODO(mac):`.
Tüm TODO(mac)'ler `docs/TODO_MAC.md`'de listelenir.

## Teknik temel
- SwiftUI + ARKit + RealityKit (ARView, `UIViewRepresentable`). Minimum iOS 17. Swift 5 dil modu.
- XcodeGen: `project.yml`; `.xcodeproj` üretilir, git'e girmez. Mac'te `xcodegen` ile oluşur.
- Bundle ID: `com.CHANGEME.tezgahar` — `Config/Brand.xcconfig` içinde (`PRODUCT_BUNDLE_IDENTIFIER`,
  görünen ad `INFOPLIST_KEY_CFBundleDisplayName` / `PRODUCT_DISPLAY_NAME`). DEVELOPMENT_TEAM boş (Mac'te Signing'de seçilir).
- Info.plist (project.yml `info.properties`): NSCameraUsageDescription, NSPhotoLibraryAddUsageDescription (Türkçe).
  Mikrofon YOK. `UIRequiredDeviceCapabilities`'e `arkit` EKLENMEZ (desteklemeyen cihazda Türkçe mesaj gösterilecek).
- Saf mantık: `Packages/TezgahCore` (Swift Package; sadece stdlib + Foundation; XCTest). Uygulama local package olarak
  bağlanır. İçerik: PolygonBuilder (izdüşüm, winding, ear-clipping, kendini kesme kontrolü, UV), ölçü (alan, kenarlar),
  fiyat, BrandConfig/Catalog modelleri ve JSON çözümleme, WhatsApp mesaj/URL üretimi, para biçimi,
  yüzey filtresi (SurfaceFilter: sınıf + zeminden yükseklik).
- Uygulama dosyaları (mantıklı ayrım): `ARSessionManager`, `CounterMeshFactory` (MeshDescriptor; üst yüz + ön kenar bandı),
  `CatalogStore`, `BrandConfig` (yükleme + tema), `RecordingManager` (ReplayKit), `PhotoSaver`, `Views/`.
- `.gitignore` Xcode standardı (DerivedData, xcuserdata, `*.xcodeproj`, `.build/`, `.swiftpm/`). `.gitattributes`: LF.

## Cihaz desteği
- `ARWorldTrackingConfiguration.isSupported` değilse tam ekran Türkçe mesaj (AR'siz cihaz / simülatör).
- LiDAR (`supportsSceneReconstruction(.mesh)`): `sceneReconstruction = .mesh`, `frameSemantics.insert(.sceneDepth)`
  (destekleniyorsa); raycast'ler daha hassas. LiDAR yoksa yatay plane detection. İkisi aynı arayüz; UI `hasLiDAR` bilir.
- `planeDetection = [.horizontal]`, `environmentTexturing = .automatic` (yansıma/ışık ortama uyar).
- Occlusion (v2-a, `AppConfig.occlusionEnabled`, vars. açık): LiDAR'da `sceneUnderstanding.options` `.occlusion`
  (tezgahtaki eşyalar taşın önünde); taş LiDAR'da yüzeyin **+8 mm** üstünde (`occlusionSurfaceOffset`; gürültülü sahne
  mesh'i taşı delmesin), çizim işaretleri de aynı kadar yukarıda. People occlusion (`.personSegmentationWithDepth`,
  sceneDepth ile birlikte destekleniyorsa; LiDAR şart değil). LiDAR'sız cihazda sahne occlusion'ı sessizce kapalı.
- Yüzey filtresi (v2-b, `AppConfig.surfaceFilterEnabled`): saf mantık TezgahCore `SurfaceFilter` (testli). Sıra:
  plane sınıfı (floor/ceiling/seat/wall/window/door → ret, table → kabul) → LiDAR mesh sınıfı (`.meshWithClassification`,
  dokunulan noktanın 5 cm çevresindeki yüzlerin çoğunluğu; floor → ret, table → kabul) → sınıfı belirsiz plane kabul
  (`heightCheckUnclassifiedPlanes` false) → zeminden 0.80–1.00 m yükseklik filtresi (zemin: `.floor` sınıflı en alçak
  plane, yoksa ≥0.3 m² ve kameranın ≥1.1 m altındaki en alçak plane). Zemin bilinmiyorsa kamera bandı: nokta
  kameranın `AppConfig.counterBelowCameraMin..Max` (0,15–0,90 m) altındaysa kabul, değilse ret (QA-1, 2026-12-19).
  Sonsuz plane'de `.table` da yükseklikten geçer (QA-2). Yüksekliği denetlenemeyen isabet tezgah yüksekliği olarak
  hatırlanmaz ve "yaklaşık" sayılır. Zemin yoksa yedek: kameranın ≥0,6 m altındaki en alçak plane + 0,90, o da yoksa
  kamera y − 0,45 (`cameraHeight`, yaklaşık). Ret → 2 sn Türkçe ipucu. `.table` plane varsa ilk ipucu "Tezgah bulundu,
  köşelerine dokun". Mac'te her `git pull` sonrası `bash tools/update.sh` (xcodegen dahil); teşhis ilk satırı = commit.

## Akış
1. Açılış: ARCoachingOverlayView (goal `.horizontalPlane`) + ipucu "Telefonu tezgahın üstünde yavaşça gezdir";
   takip ilk kez normal olunca bir kez "Tezgahın tamamını görmek için bir adım geri çekil" (0,5x yok: ARKit dünya
   takibi yalnız geniş açı kamera; `start()` video formatlarını Console "AR"a yazar).
2. Sınır çizme: dokunma → dokunma zinciri `resolveTap` (existingPlaneGeometry → estimatedPlane → existingPlaneInfinite → hatırlanan tezgah yüksekliği → zemin+0,90 m; son ikisi "yaklaşık"; beyaz/desensiz tezgah için, cihaz testi 2026-12-17)  → küçük işaret + noktalar
   arası çizgi; sınırsız nokta (L/U). Butonlar "Geri al", "Sıfırla", "Bitti" (≥3 nokta).
3. Taş giydirme ("Bitti", v4): noktalar köşelerin **ortanca** y'sindeki tek yatay düzleme izdüşürülür
   (`PolygonBuilder.planeHeight`); ear-clipping; MeshDescriptor; normaller açıkça (0,1,0), üçgenler +y'den bakınca CCW
   (RealityKit ön yüzü; `faceCulling = .back`, `AppConfig.stoneCullsBackFaces`); yüzeyin **+2 mm** üstünde.
   UV: `TextureFrame` — u taşın en uzun kenarı boyunca, orijin taşın o eksendeki sınır kutusu köşesi, metre /
   `texture_size_cm` (vars. 60); sampler **mirrorRepeat** (dikişsiz). Ön kenar bandı (2 cm) **varsayılan kapalı**
   (`AppConfig.frontBandEnabled`; ileride kenar bazında). PhysicallyBasedMaterial: roughness 0.4, clearcoat 0.15,
   specular 0.5, metallic 0; ışık RealityKit IBL (`environmentTexturing`), kamera greni varsayılan açık.
   Mesh dünyaya sabit (ARAnchor + AnchorEntity).
4. Taş seçimi: altta yatay kaydırmalı katalog (küçük resim + marka + ad); dokununca malzeme anında değişir, AR oturumu
   kapanmaz/yeniden başlamaz; doku önbelleği.
5. Ölçü: alan (m²) + kenar uzunlukları (m) ekranda (kenar etiketleri ekrana izdüşür); LiDAR yoksa "yaklaşık" etiketi.
6. Fiyat/teklif: alan × (ürün `price_per_m2` ?? BrandConfig `default_price_per_m2`), BrandConfig para birimiyle Türkçe
   biçim. "WhatsApp'tan Teklif Al" → `https://wa.me/<numara>?text=<url-encoded>`; mesaj: firma adı, taş adı + kodu,
   kenarlar, alan, tahmini fiyat, "AR ile ölçülmüştür, kesin ölçü için keşif gerekir".
7. Fotoğraf = **Gerçekçi fotoğraf** (v4, Core Image 2D birleştirme, LiDAR şart değil): `captureHighResolutionFrame`
   (yoksa currentFrame) → TezgahCore `PhotoGeometry.plan` (poligon kameranın ≥0,1 m önüne kırpılır, doku dikdörtgeni
   taş çerçevesinde; köşesi kamera arkasına düşerse kamera hizalı çerçeve; DLT homografi) → maske = poligon ∩ (varsa)
   aynı karede SAM bölgesi (delikler doldurulmaz: eşyalar önde; kapsama < %50 ise yok sayılır), 1,5 px yumuşatma →
   doku 2x2 aynalı blok + CIAffineTile + CIPerspectiveTransform → ışık: `ShadingMap` (320 px luminans, maskeli
   normalize bulanıklık, kazanç (L/ort)^0.8, büyük parlamalar eklenir) + ARKit ambient (0,75–1,15) → 0,5 px blur +
   gren → CIBlendWithMask → portre. Sonuç ekranı: önce/sonra, Kaydet (add-only), Paylaş. Hata → eski
   `arView.snapshot` fotoğrafı + neden.
8. Video: ReplayKit `RPScreenRecorder` (mikrofon kapalı). Kayıtta tüm kontroller gizli, sadece küçük durdur butonu;
   `stopRecording(withOutput:)` → geçici dosya → Fotoğraflar → paylaş menüsü. Arka plana geçince güvenle durur.

## White-label
- `Resources/Brand/BrandConfig.json`: company_name, logo (dosya adı), primary_color (hex), whatsapp_number,
  currency (ISO), default_price_per_m2. `Resources/Brand/<logo>.png`.
- `Resources/Catalog/catalog.json` + `Resources/Catalog/Textures/` (klasör referansı): id, brand, name, code,
  material, texture, texture_size_cm, price_per_m2 (ops).
- Yeni firma = bu dosyalar + `Config/Brand.xcconfig` (bundle id, ad) + AppIcon değiştir, derle. README anlatır.
- Demo katalog: `tools/make_demo_catalog.py` (Python `-I`) → `../tezgah-app` demo kataloğundan (clean/*.jpg +
  products_kuvars.json) üretir. Demo BrandConfig: nötr demo marka, WhatsApp numarası yer tutucu (kullanıcı girer),
  varsayılan 8350 TRY/m² (yer tutucu). Demo dokular markalara ait: repo herkese açık yapılacaksa çıkarılmalı.

## Arayüz
Türkçe, sade, premium: kamera tam ekran, kontroller yarı saydam (material blur) paneller, büyük dokunma alanları
(≥44pt), BrandConfig ana rengi vurgu rengi. Metinler tek yerde (`Strings.swift`).
"Odak" düzeni (v4): ekranın ≥%65'i kamera. Güvenli alan yüksekliği < `AppConfig.compactLayoutMaxHeight` (830 pt) →
kompakt (ince üst çubuk, tek satır simge düğmeler, küçük katalog, teşhis 9 pt / 14 satır). "Bitti" sonrası alt panel
çekmece (`PlacedPanelView`): aşağı kaydır/tutamak → tek satır (taş, alan · fiyat, foto, WhatsApp).

## Kurallar
- `../tezgah-app` ve Android projesine yazma. C diskinde büyük dosya yok.
- Ağ çağrısı yok, API anahtarı yok. İndirme yok. Yayın/push yok (GitHub'a kullanıcı yükler).
- Her adım `docs/IOS_LOG.md`'ye 2-4 satır. Kod/yorum İngilizce, UI Türkçe, rapor Türkçe.

## Sonraki turlar (kullanıcı onayı 2026-12-14; v1 bitene kadar YAPMA) — v2-a, v2-b ve v3 yapıldı (2026-12-14; derlenmedi, Mac doğrulaması bekliyor: docs/TODO_MAC.md)
v1 (yukarıdaki akış) bitip commit'lendikten sonra, sırayla:
- **v2-a Occlusion:** Yukarıdaki "Occlusion YOK" kuralı v2'de kalkar. LiDAR'lı cihazda `arView.environment.sceneUnderstanding.options`
  içine `.occlusion` (sahne mesh'i eşyaları taşın önüne alır); destekleniyorsa people occlusion
  (`frameSemantics` `.personSegmentationWithDepth`, el/insan önde). LiDAR'sız cihazda occlusion yok (sessizce kapalı).
  Ayar: `Config.occlusionEnabled`.
- **v2-b Otomatik tezgah yüzeyi:** `ARPlaneAnchor.isClassificationSupported` ise plane sınıflandırması: `.floor`/`.seat`/
  `.ceiling` reddedilir, `.table` tercih edilir (tezgah büyük olasılıkla `.table`; `.none`/`.unknown` kabul + "yaklaşık"),
  zemine dokununca Türkçe ipucu. LiDAR'da mesh sınıflandırması (`ARMeshClassification.table`) ile destek. Sınıflandırma
  desteklenmiyorsa (eski cihaz) yükseklik filtresi yedeği (zeminden 0.80–1.00 m; Android `HeightFilter.kt` mantığı).
- **v3 Tek dokunuşla seçim (SAM):** Apple'ın resmi Core ML dönüşümü `apple/coreml-sam2.1-tiny` (Hugging Face, Apache-2.0;
  ImageEncoder + PromptEncoder + MaskDecoder, FLOAT16, toplam ~80 MB). Model dosyaları git'e girmez: `tools/fetch_models.sh`
  Mac'te indirir (indirme kullanıcı onayıyla). Akış Android tur C ile aynı: dokun → kare dondur → maske → kontur →
  Douglas-Peucker → plane'e ışın kesişimi → köşe önerisi (düzenlenebilir); manuel işaretleme her zaman yedek.
  Saf kontur/sadeleştirme/koordinat mantığı TezgahCore'da testli. Referans: Android `sam/MaskOps.kt`, `SamCoords.kt`.

## Teşhis modu
Üst rozete 2 sn basınca açılır/kapanır (Release dahil): ARKit noktaları/plane'leri + LiDAR, takip, plane listesi, zemin/tezgah y, son dokunuş zinciri, SAM süre/skor. Cihaz testi videolarında AÇIK çekilmeli.
