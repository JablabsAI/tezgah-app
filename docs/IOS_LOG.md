# iOS geliştirme günlüğü

## 2026-12-14 — İlk tam sürüm (ios-ajani, Windows; derlenmedi)

- **Yapı:** XcodeGen `project.yml` (TezgahAR app + TezgahARCoreTests, iOS 17, Swift 5 modu), `Config/Brand.xcconfig`
  (bundle id `com.CHANGEME.tezgahar`, görünen ad, DEVELOPMENT_TEAM boş), Info.plist anahtarları `info.properties`'te
  (kamera + Fotoğraflar'a ekleme Türkçe; mikrofon yok; `arkit` required capability yok). Brand/ ve Catalog/ klasör
  referansı → bundle'da `Brand/...`, `Catalog/Textures/...`; kod `AppConfig` ile aynı alt klasörleri kullanır.
- **TezgahCore** (sadece stdlib + Foundation): PolygonBuilder (izdüşüm, winding, tekrar/eşdoğrusal temizliği,
  kendini kesme, ear-clipping, dış normaller, ön kenar seçimi, üst yüz + 2 cm ön bant, UV metre/doku boyu, bant UV'si
  üst yüzle sürekli; üçgen yönü normale göre otomatik), CounterMeasurement, Pricing + PriceEstimate, TurkishFormat
  (elle tr_TR biçimi: deterministik), HexColor, BrandConfig/CatalogItem/Catalog (snake_case CodingKeys, varsayılanlar),
  QuoteMessage (Türkçe mesaj + RFC 3986 percent-encoding + wa.me). Android `Polygon.kt`/`Slab.kt`/`Quote.kt`'dan uyarlandı.
- **Testler:** 5 dosya, ~45 test (kare/L/U, ters winding, eşdoğrusal, tekrar, kendini kesen, <3 nokta, alan/kenar,
  UV 60 cm → 1.2 m = 2.0, ön kenar seçimi + yedek, bant UV sürekliliği, üçgen yönü = normal, fiyat/biçim, WhatsApp URL
  round-trip, JSON çözümleme, repo demo verisinin geçerliliği). Beklenen değerler elle/Python ile hesaplandı.
- **Uygulama:** AppState (marka → katalog → AR desteği → kamera izni), ARSessionManager (LiDAR: mesh + sceneDepth;
  yatay plane, environmentTexturing automatic, occlusion yok, coaching `.horizontalPlane`, raycast existingPlaneGeometry →
  estimatedPlane, ARAnchor + AnchorEntity, kare güncellemesinde coaching/takip durumu), CounterMeshFactory
  (MeshDescriptor, PBR roughness 0.25, metallic 0, repeat sampler), CatalogStore (küçük resim + doku önbelleği),
  BrandLoader/BrandTheme, RecordingManager (ReplayKit, mikrofon kapalı, `stopRecording(withOutput:)`), PhotoSaver
  (add-only), ShareSheet, CounterViewModel (akış, kenar etiketleri 20 Hz), Views/ (ARScreen, ARContainerView, kontrol
  paneli, katalog şeridi, ölçü/fiyat kartı, kenar etiketleri, kayıt modu, desteklenmeyen cihaz, izin reddi, hata ekranı).
  Tüm UI metinleri `Support/Strings.swift`; WhatsApp mesaj kalıbı test edilebilsin diye TezgahCore `QuoteMessage.Phrases`'te.
- **Veri:** `tools/make_demo_catalog.py` → 10 kuvars (Calisco, Silestone, Coante önde), dokular bayt bayt kopya.
  `tools/make_brand_placeholders.py` → logo (512, RGBA), AppIcon (1024, RGB), AccentColor (#9C6B43). Demo marka
  "Tezgah Stüdyo", WhatsApp `900000000000` yer tutucu (uygulama bunu algılayıp uyarı verir), 8350 TRY/m².
- **Kontrol:** `tools/static_check.py` geçti (JSON, project.yml yolları, dokular, parantez dengesi, ağ API'si yok, kodda
  marka sabiti yok, CRLF yok). Her Swift dosyası derleyici gözüyle tekrar okundu.
- **TODO(mac): 12** (10 Swift + 2 project.yml) → `docs/TODO_MAC.md`.
- **Risk:** RealityKit üçgen yönü (taş görünmezse tek satır), sampler/roughness init imzaları, Swift 6 Sendable uyarıları
  (Swift 5 modunda hata değil), ReplayKit dosya uzantısı. Xcode 16+ varsayıldı.

## 2026-12-14 — v2-a occlusion + v2-b otomatik tezgah yüzeyi (ios-ajani, Windows; derlenmedi)

- **v2-a:** LiDAR + `AppConfig.occlusionEnabled` → `sceneUnderstanding.options.insert(.occlusion)`; people occlusion
  (`.personSegmentationWithDepth`, sceneDepth ile birleşimi `supportsFrameSemantics` ile kontrol, LiDAR şart değil).
  Z-fighting: LiDAR'da taş `occlusionSurfaceOffset` = 8 mm (gürültülü sahne mesh'i taşı delmesin; 2 cm bant boşluğu
  gizler), çizim işaretleri/çizgileri de aynı kadar yukarıda; etiket yüksekliği `session.surfaceOffset`. Fotoğraf/video
  ek iş yok (render edilen kare). LiDAR'sız: sahne occlusion'ı sessizce kapalı.
- **v2-b:** TezgahCore `SurfaceFilter` (SurfaceClass, floorY, isHeightAllowed, dominantClass, decide; Android
  `HeightFilter.kt` + sınıf mantığı) + `SurfaceFilterTests` (14 test, değerler elle). Uygulama: `AR/SurfaceClassification.swift`
  (ARPlaneAnchor/ARMeshClassification → SurfaceClass, plane listesi + alan, `.table` plane var mı, LiDAR mesh oylaması
  5 cm / %60), `ARSessionManager.raycastHorizontal` → `SurfaceHit` (plane sınıfıyla), `evaluateSurface`, LiDAR'da
  `.meshWithClassification`. Ret → 2 sn Türkçe ipucu (toast süresi `showBriefToast`) + uyarı titreşimi; `.table` plane
  varsa "Tezgah bulundu, köşelerine dokun". CLAUDE.md Cihaz desteği + README Bilinen sınırlar güncellendi.
- **Kontrol:** `python -I tools/static_check.py` geçti; değişen Swift dosyaları derleyici gözüyle tekrar okundu
  (parametre gölgeleme, `Optional.none` belirsizliği için case adı `unknown`, `??`/`.none` tuzağı yok).
- **TODO(mac): 16** (+6 yeni: plane Classification şekli, sahne occlusion + foto/video, people occlusion birleşimi,
  8 mm ayarı, mesh oylaması, yüzey filtresi cihaz testi) → `docs/TODO_MAC.md`.
- **Risk:** ARKit tezgahı `.table` yerine `.seat` sınıflarsa köşe konamaz (hızlı çıkış: `surfaceFilterEnabled = false`);
  sınıfı henüz belirlenmemiş zemin plane'i kabul edilir (karar gereği; `heightCheckUnclassifiedPlanes` ile sıkılaştırılabilir).
