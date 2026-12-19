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

## 2026-12-14 — v3 tek dokunuşla tezgah seçimi (SAM 2.1 Tiny, Core ML) (ios-ajani, Windows; derlenmedi)

- **Model:** `tools/fetch_models.sh` (Mac, bash 3.2 + curl, `set -euo pipefail`): 3 .mlpackage (Manifest.json, model.mlmodel,
  weights/weight.bin) `Resources/ML/`'ye; model.mlmodel sha256 doğrulanır (değerler `D:\tezgah-app\models\sam21-tiny-spec\`
  dosyalarından, script fonksiyonlarıyla yerelde eşleşti), varsa atlar, önce `.download-*` geçici klasörüne iner.
  `.gitignore`: `Resources/ML/*.mlpackage`. project.yml: üç paket `type: file`, `buildPhase: sources`, `optional: true`
  (derlenip .mlmodelc olsun). Kod üretilen model sınıflarını kullanmaz. İndirme yapılmadı.
- **TezgahCore (saf, testli):** `MaskOps` (Android MaskOps.kt portu: eşik, 4-bağlı bileşen + yakın arama, delik doldurma,
  Moore kontur, DP açık/kapalı, 4..12 aralığı), `SamCoords` (`Affine2D` = CGAffineTransform anlamı, dönüş/ters dönüş,
  `SamFrameGeometry`: view ↔ görüntü (displayTransform) ↔ 1024 **gerilmiş** model ↔ 256 maske, `maskToView`;
  `PinholeCamera` ışını (u → +x, v → −y, −z bakış) + `Ray3` yatay düzlem kesişimi; `HalfFloat`), `SamPipeline`
  (maske → dünya köşeleri; ret: noMaskAtTap / lowScore / maskFraction / rayMissedPlane / tooFar / area / selfIntersecting).
  Testler: `SamMaskOpsTests` (9), `SamCoordsTests` (11), `SamPipelineTests` (8); beklenen değerler elle + Python aynası
  (kontur/DP sonuçları ve uçtan uca köşe/alan: 0.328145 m²).
- **Uygulama:** `ML/SamSegmenter` (`MLModel(contentsOf:)` + `MLDictionaryFeatureProvider`, `.cpuAndGPU`, seri kuyruk,
  arka planda bir kez yükleme, encode/decode async, 3 maskeden en yüksek skor; çıktı okuma dataType'a göre float16
  (bit dönüşümü) / float32 / double, strides dikkate alınır; giriş: capturedImage → `oriented(.right)` → 1024²'ye ger →
  32BGRA, tek CIContext), `ML/SamOverlayRenderer` (ana renk %45 maske, view boyutunda), `ARSessionManager`
  (`hasHorizontalPlane`, `captureSamFrame`: displayTransform + intrinsics (imageResolution'a ölçekli) + kamera pozu),
  `CounterViewModel` (idle → awaitingTap → detecting → showingMask; yüzey filtresi; 1 sn maske; köşeler mevcut listeye;
  ret → "Algılanamadı, köşeleri elle işaretle"; Vazgeç / Geri al / Sıfırla iptal eder; nesil sayacı), `ControlPanelView`
  ("Tek dokunuşla seç" / "Vazgeç" / ilerleme), `ARScreen` (maske katmanı, ipuçları). Süreler Logger (kategori SAM):
  yükleme, hazırlama, encode, decode (prompt), kontur, toplam. AppConfig `sam*`, `Strings.Sam`.
- **Kontrol:** `python -I tools/static_check.py` geçti (opsiyonel project.yml yolları artık atlanıyor); `bash -n` fetch
  script; TezgahCore'da platform import'u yok; CRLF yok; TODO_MAC.md ↔ koddaki TODO(mac) satırları birebir eşleşti.
- **TODO(mac): 25** (22 Swift + 3 project.yml; +7 yeni: .mlpackage derleme fazı, model girişi görünümü, Float32 prompt
  girişleri, `withUnsafeBytes`, maske katmanı hizası, köşe ışın yönü, SAM eşikleri) → `docs/TODO_MAC.md`.
- **Risk:** xcodegen .mlpackage'ı kaynak değil kaynak-dosya (resource) yaparsa model bulunmaz (buton gizli kalır, çökme yok);
  displayTransform/ışın işaret kuralı yanlışsa maske/köşeler kayar (tek yerde düzeltilir: TezgahCore); ilk yükleme süresi
  (GPU özelleştirme) birkaç sn olabilir; encode süresi cihazda ölçülmeli.

## 2026-12-18 — Düzeltme 1: beyaz tezgahta "Yüzey bulunamadı" (ios-ajani, Windows; derlenmedi)

- **Cihaz testi 1 (2026-12-17):** 3bcc352 derlendi ve iPhone'da açıldı; düz beyaz parlak laminat tezgahta her dokunuşta
  (manuel + SAM) "Yüzey bulunamadı" → existingPlaneGeometry ve estimatedPlane boş (büyük olasılıkla LiDAR'sız cihaz).
- **Yedek zinciri** (`ARSessionManager.resolveTap` → `TapResolution`): existingPlaneGeometry → estimatedPlane →
  existingPlaneInfinite (en yakından uzağa, ilk kabul edilen; v2-b filtresi her sonuca; sonsuz plane sınıfsızsa da
  yükseklik kontrolü, kameradan ≤ 4 m) → hatırlanan tezgah yüksekliği (ilk kabul edilen ölçülmüş dokunuşun y'si; yoksa en
  büyük `.table` ya da zeminden 0,80–1,00 m'deki en büyük plane; zemin biliniyorsa aralık dışı hatırlanan y yok sayılır)
  → zemin + `assumedCounterHeight` (0,90). 4-5: `arView.ray(through:)` ışını ile y = sabit düzlem kesişimi. Her nokta
  `HitSource` taşır; 4-5 kaynaklı köşe varsa ölçü "yaklaşık" (LiDAR'da da; kart + WhatsApp). Gerçekten gözlenen yüzeyin
  reddi (plane sınırı içi, LiDAR derinliği) zinciri bitirir (v2-b zemin reddi korunur; `observedRejectionStopsChain`).
  "Yüzey bulunamadı" yalnızca tüm zincir boşsa. "Sıfırla" hatırlanan yüksekliği siler.
- **SAM:** dokunma noktası aynı zincirden; köşe düzlemi y'si = zincirin y'si; köşeler dokunuşun kaynağını alır.
- **İpucu:** coaching sonrası ~8 sn tezgah yüksekliğinde yüzey yoksa ya da 2 ardışık "bulunamadı" → "Beyaz veya parlak
  tezgahlarda üzerine bir kitap, havlu ya da gazete koyup telefonu yavaşça gezdir." (ilk köşe ipucunun yerine + 6 sn toast).
- **Teşhis modu (gizli, Release'te de):** üst rozete 2 sn bas → `debugOptions` (özellik noktaları, anchor geometri/orijin,
  LiDAR'da sahne mesh'i) + üstte 12 pt monospaced metin (LiDAR, plane/mesh sınıflandırma, takip + neden, yatay plane
  sayısı + en büyük 5'in y/alan/sınıfı, zemin y, hatırlanan tezgah y, son dokunuşun zincir adımları ve sonucu, SAM süre/
  skor/köşe/ret). Logger kategori "AR": her dokunuş tek satır. Yeni dosya `AR/Diagnostics.swift`.
- **TezgahCore:** `CounterHeight.swift` (HitSource, CounterHeightPlane, planeCandidateY, fallbackPlane, intersect
  (mevcut `Ray3` + mesafe), isRejectionFinal, filterSettings, isCounterSurfaceKnown, isMeasurementApproximate) +
  `CounterHeightTests` (15 test; değerler elle: ör. kamera 1,45 m, ışın (0,−0,3,−1), düzlem 0,90 → z = −1,8333, mesafe 1,914).
- **Kontrol:** `python -I tools/static_check.py` geçti; TODO_MAC.md ↔ kod TODO(mac) satırları birebir; değişen dosyalar
  derleyici gözüyle okundu (isim çakışması için `ARDiagnostics` / `SessionLog`, `DiagnosticsStore` init içinde, uzun `+`
  zincirleri yerine interpolasyon, `onLongPressGesture(minimumDuration:perform:)`).
- **TODO(mac): 26** (23 Swift + 3 project.yml; +4 yeni: `existingPlaneInfinite`, `ray(through:)`, `DebugOptions`, beyaz tezgah
  cihaz testi). Eski derleme maddeleri 3bcc352 derlendiği için büyük olasılıkla tamam (TODO_MAC.md başındaki not).
- **Risk:** LiDAR'sız cihazda zemin de görülmemişse (hiç plane yok) zincir yine boş kalır → ipucu (kitap/havlu). Zemin
  plane'i tezgahın altına doğru genişlemişse tezgaha dokunuş "zemin" diye reddedilebilir (teşhis satırında `plane: red
  class=floor`) → `observedRejectionStopsChain = false`. Varsayılan 0,90 m yanlışsa köşeler biraz kayar (yaklaşık etiketi var).

## 2026-12-19 — QA düzeltme turu (docs/QA_REPORT.md; ios-ajani, Windows; derlenmedi)

- **QA-1/2/3 (yanlış yükseklik / bulunamadı):** TezgahCore `SurfaceFilter`: zemin bilinmezken kamera-göreli tezgah bandı
  (kameranın 0,15–0,90 m altı; dışı `.rejected(.cameraDrop)`, içi `.accepted(.cameraBand)`), `heightCheckTables`
  (sonsuz plane'de `.table` da yükseklik/bant kontrollü), QA-7 (sınıfsız plane zemine < 0,40 m → ret), `floorEvidence`
  (zemin neden yok), `planesBelowCamera` (kamera üstü + tavan yok sayılır). `CounterHeight`: `HitQuality` (`.unverified`
  hatırlanmaz + "yaklaşık"), `planeCandidateY` aralık/bant içi (masa öncelikli), `floorCandidateY` + `HitSource.cameraHeight`
  yedekleri, `reportsRejection` (QA-5). Uygulama: `SurfaceContext` (plane'ler, zemin, kamera y tek yerde), teşhis ilk satırı
  `sürüm <commit>`, zemin nedeni, plane'lerin kamera altı mesafesi; tap satırında kamera y + zemin.
- **QA-4/6/8/9:** ipucu sıfırlama, "bulunamadı" titreşimi + `toastID`; papyon → "Çizgiler kesişiyor" (`fanArea`);
  katalog kayıplı + esnek tipler (`Catalog.decodeReport`, Logger "Catalog").
- **QA-P1..P4, QA-10:** `project.yml` post-build "Git commit -> Info.plist" (`TezgahGitCommit`, asla kırmaz),
  `ENABLE_USER_SCRIPT_SANDBOXING: NO`; `tools/update.sh` (pull + modeller + xcodegen) README ana yolu; modeller zorunlu;
  `Config/Local.xcconfig` (`#include?`, örnek dosya, gitignore); fetch_models revizyon + weight.bin sha256 (boşsa uyarı);
  README cihaz testi videoları (Denetim Merkezi kaydı).
- **Testler:** +19 yeni / 4 güncellenen XCTest (toplam ~96) (CounterHeight +9, SurfaceFilter +6, PolygonBuilder +1, ModelDecoding +3;
  `testInfinitePlaneIsHeightChecked`, `testCatalogItemMissingTexture…`, `testApproximateSources`, `testRejectionFinality` güncellendi). Beklenen
  değerler elle + float32 Python aynasıyla doğrulandı (ör. kamera 0, zemin parçası −1,4 → köşe y −0,5, ışın (0,−0,5,−1) → z −1,0;
  eski zincir z −2,8 = 7,84x alan).
- **Kontrol:** `python -I tools/static_check.py` geçti (yeni: derleme süreci dosyaları); `bash -n` iki script; TODO_MAC.md ↔
  kod/yml/sh TODO(mac) birebir; değişen Swift dosyaları derleyici gözüyle okundu.
- **TODO(mac): 33** (27 Swift + 4 project.yml + 2 fetch_models.sh; +4 yeni: git commit fazı, kamera bandı ayarı, HF revizyonu,
  weight.bin sha). CLAUDE.md'deki yüzey filtresi paragrafı bu turla eskidi (ana oturum güncelleyebilir).
- **Risk:** bant 0,15–0,90 m uzun boylu kullanıcıda (telefon tezgahın >0,90 m üstünde) gerçek tezgahı reddedebilir
  (teşhis `kamera altı=`), zemin görülmeden yemek masası (≈0,70 m altta) bant içinde kalır; post-build fazının Info.plist'ten
  sonra çalışması Mac'te doğrulanmalı (yoksa `sürüm ?`, derleme yine geçer).

## 2026-12-19 — v4: sade ekran + gerçekçilik (cihaz testi 2 sonrası; ios-ajani, Windows; derlenmedi)

- **Cihaz testi 2 (iPhone 11, LiDAR yok, Xcode 16.0, derlendi + çalıştı):** takip/SAM iyi; taş "üstüne yapıştırılmış
  blok" gibi (her kenarda 2 cm bant), içinde köşegen "dağ" biçimli açık/koyu kırık, ışık düz, ekran küçük telefonda dolu.
- **Köşegen kırığın kök nedeni (kodda üç şüphe tek tek kontrol edildi):** (a) düzlemsellik DEĞİL — `projectToHorizontalPlane`
  y'yi atıyordu, tüm üst yüz `topOffset`'te; (b) sarım DEĞİL — `appendTriangle` her üçgeni +y normaline göre çeviriyordu
  (2D CCW → 3D'de −y idi, düzeltiliyordu), normaller açık (0,1,0); (c) **NEDEN:** UV dünya x/z eksenine hizalı ve orijini
  ilk köşe; dokular dikişsiz değil (calisco-3333: sol üst açık, sağ koyu), `repeat` sampler karo sınırında sert açık/koyu
  çizgi çiziyor; dünya eksenleri taş kenarına açılı olduğundan iki dikiş (u=1 ve v=1) taşın üstünde köşegen bir "basamak/dağ"
  oluşturuyordu. Düzeltme: `TextureFrame` (u = en uzun kenar, orijin = o çerçevedeki sınır kutusu köşesi → 60 cm derin
  tezgahta derinlik boyunca dikiş yok, uzunluk boyunca dikişler kenara dik) + `mirrorRepeat` sampler (komşu karolar ayna:
  sert çizgi yok). Ayrıca düzlem yüksekliği = köşelerin ortancası (`PolygonBuilder.planeHeight`; tek sapan köşe taşı
  kaldırmasın), `faceCulling = .back` (`AppConfig.stoneCullsBackFaces`), ön kenar bandı varsayılan kapalı
  (`AppConfig.frontBandEnabled = false`; ileride kenar bazında: sadece serbest/ön kenarlar seçilebilir).
- **Malzeme:** roughness 0.4, clearcoat 0.15 (roughness 0.15), specular 0.5, metallic 0. Işık RealityKit IBL
  (`environmentTexturing = .automatic`); `renderOptions` hiç ayarlanmıyor → kamera greni açık (grep ile doğrulandı).
  ARKit ışık tahmini canlı malzemeye eklenmedi (IBL zaten ortama uyuyor), yalnız gerçekçi fotoğrafta pozlama (0,75–1,15).
- **0,5x:** ARKit dünya takibi yalnız geniş açı kamera kullanır (bilinen kısıt); `start()` desteklenen video formatlarını
  Console "AR"a yazar (cihazda doğrulama, TODO(mac)). Coaching sonrası bir kez "Tezgahın tamamını görmek için bir adım
  geri çekil" (4 sn).
- **Gerçekçi fotoğraf (C):** TezgahCore `PhotoGeometry.swift` (`Homography` normalize DLT 4+ nokta / en küçük kareler,
  `PinholeCamera.project/depth`, Sutherland–Hodgman yakın düzlem kırpma, `PhotoGeometry.plan` (taş çerçevesi; dikdörtgen
  köşesi kamera arkasına düşerse kamera hizalı çerçeve, derinlik yalnız v'ye bağlı), iç nokta (SAM istemi), doku px/m,
  SAM kapsama, delikleri doldurmayan SAM bölgesi) + `ShadingMap.swift` (maskeli normalize bulanıklık, kazanç
  (L/ort)^0.8 kırpılmış, büyük parlama eşiği 1,3×ort). Uygulama: `ARSessionManager.capturePhotoFrame` (high-res, yedek
  currentFrame), `Capture/RealisticPhotoRenderer` (ayrı CIContext, Task.detached; poligon maskesi CG, SAM maskesi afin,
  2x2 aynalı blok + CIAffineTile + CIPerspectiveTransform, 320 px ışık haritası, 0,5 px blur + gren, CIBlendWithMask,
  portre), `Views/RealisticPhotoView` (önce/sonra kaydırıcı, Kaydet, Paylaş). Hata → eski snapshot + neden mesajı.
- **Sade ekran (A):** güvenli alan yüksekliği < 830 pt → kompakt (iPhone 11 = 818). Çizimde tek satır 44 pt düğmeler
  (Seç / Geri al / Sıfırla / Bitti), ince üst çubuk; "Bitti" sonrası `PlacedPanelView` çekmece (aşağı kaydır → tek satır:
  taş, alan · fiyat, foto, WhatsApp). Katalog/fiyat kartı kompakt; teşhis 9 pt / 14 satır.
- **Testler:** yeni `PhotoGeometryTests` (14), `ShadingMapTests` (8), `PolygonBuilderTests` +5 (ortanca düzlem, düz üst yüz
  + +y'den CCW, en uzun kenara hizalı UV (30° dönük 2,0/1,9 × 0,6 m: v 0…1), sınır kutusu orijini, bant kapalı). Beklenen
  değerler elle + Python (`D:\tezgah-app\qa-scratch\v4_expected.py`, `v4_dlt.py`: DLT aynası float32 hedeflerle, kamera
  projeksiyonu 503,100 / 396,923 px, 2828,43 px/m, 0,4^0,8 = 0,480450). Mevcut UV testleri kare için aynı kaldı.
- **Kontrol:** `python -I tools/static_check.py` geçti; TODO_MAC.md ↔ koddaki TODO(mac) birebir (script ile); yeni/değişen
  Swift dosyaları derleyici gözüyle okundu.
- **TODO(mac): 38** (32 Swift + 4 project.yml + 2 fetch_models.sh; eski 3 CounterMeshFactory maddesi kalktı/birleşti, +8 yeni: clearcoat/
  specular init, culling, dikiş/kırık cihaz kontrolü, video formatları, high-res kare, ışık haritası satır sırası,
  perspektif köşe eşlemesi, fotoğraf parametreleri).
- **Risk:** `faceCulling = .back` sarım kuralı tersse taş görünmez (tek bayrak: `stoneCullsBackFaces = false`);
  CIPerspectiveTransform köşe eşlemesi / ışık haritası satır sırası cihazda doğrulanmalı (ters görünürse tek satır);
  SAM fotoğrafta tezgah yerine eşyayı seçerse kapsama kontrolü düşürür (eşyalar o zaman taşın altında kalır);
  high-res kare + SAM encode ile fotoğraf 1-2 sn sürebilir. Kalan: kenar bazında bant seçimi, canlı AR'da ışık tahmini
  ile renk uyarlama (abartmamak için yapılmadı).

## 2026-12-19 — v5: kapsam teşhisi + delikler + çoklu seçim (ios-ajani, Windows; derlenmedi, cihazda çalıştırılmadı)

- **Görev değişti (ürün sahibi eki):** önce kanıt; compositor varsayılan yapılmaz. Teşhis: `docs/REALISM_DIAGNOSIS.md`
  (her madde "Doğrulandı (dosya:satır)" / "Hipotez (cihaz testi)"; kısmi kaplama için (a) maske, (b) sadeleştirme,
  (c) izdüşüm, (d) oklüzyon, (e) kadraj dışı, (f) manuel ayrı ayrı; ölçümler: demo dokular 0,79–1,69 px/mm, PBR değerleri,
  environmentTexturing/lightEstimation kullanımı; RealityKit vs Metal compositing karşılaştırması).
- **Doğrulanan:** `finish()` tek düz poligon; `buildCounter` bant yeteneği var ama v4'te kapalı (videodaki bant v3);
  `MaskOps.extract` tek bileşen + `fillHoles` + 4…12 köşe; SAM tek kare (kadraj dışı tezgah poligona giremez, (e)).
- **Yapılan (hepsi AppConfig bayrağıyla geri alınır):** SAM delikleri korunur (`samKeepsHoles`), çoklu seçim düzlemde
  birleşir (`samMultiRegion`, TezgahCore `RegionUnion`), köşe sürükleme (`cornerDragEnabled`, `PolygonEditing`),
  "Hariç tut" elle delik (`excludeEnabled`), delikli ear-clipping (`PolygonHoles.swift`, köprü yöntemi), `buildCounter(holes:)`,
  gerçekçi fotoğrafta delikler (`photoUsesHoles`), katalog `finish` / `normal_texture` (normal map çizilmez) +
  `StoneMaterialParameters` (`useCatalogFinish`), mipmap'li doku + Console px/mm (`textureExplicitMipmaps`).
  "Geri al" adım yığını (köşe / delik / birleşim / köşe taşıma). Teşhis görünümleri: Maske, Kontur, Poligon,
  Oklüzyon kapalı (yalnız teşhis; kapanınca geri açılır) + SAM/geometri satırları.
- **Yapılmayan:** canlı Metal compositing (tasarım + risk, teşhis belgesi bölüm 5), kenar bazında ön yüz, otomatik
  lavabo/ocak tanıma (yok; UI "boşluk" der), normal map çizimi. CLAUDE.md (iOS) akış/teşhis bölümü güncellenmeli
  (ana oturum; öneri: 3b "Kapsam" maddesi = bu girdinin "Yapılan" satırı).
- **Testler:** yeni `CoverageV5Tests` (18; delikli üçgenleme, buildCounter delik filtreleri, MaskOps delik/bileşen/
  kontur oranı, birleşim, köşe taşıma, SAM delikleri düzlemde, UV ölçeği, finish eşlemesi, px/mm). Beklenen değerler
  `D:\tezgah-app\qa-scratch\v5_holes.py` (üçgenleme aynası: 8/14/10/7 üçgen, alanlar 12 / 1,36 / 2,44 / 14,5) ve
  `v5_expected.py` (0,019552 m², 0,855, 1,1741, 0,5841, 0,0361, 20591/21000, 1,6867 px/mm). Windows'ta `swift test`
  ÇALIŞTIRILAMADI.
- **Kontrol:** `python -I tools/static_check.py` geçti; TODO_MAC.md ↔ kod birebir (script; eski satır numaraları
  güncellendi); değişen Swift dosyaları derleyici gözüyle okundu; v4 dosyaları (PlacedPanelView, RealisticPhotoView,
  RealisticPhotoRenderer, CounterMeshFactory) yeniden gözden geçirildi, yeni hata bulunmadı.
- **TODO(mac): 42** (36 Swift + 4 project.yml + 2 fetch_models.sh; +4: CreateOptions/mipmap, TextureResource boyut
  özellikleri, gesture delegate izolasyonu, `disablePersonOcclusion`).
- **Risk:** birleşim 5 mm ızgarada yarım hücre (≈2,5 mm) içeri çeker; kesişen kontur (dar parçalar) "Çizgiler
  kesişiyor" verebilir; nesne deliği (kettle) başka açıdan bakınca arkasında eski tezgah görünür (görüntü izdüşümü);
  pan jesti köşe yakınındaki dokunuşu sürükleme sayabilir (44 pt); `disablePersonOcclusion` adı doğrulanmadı.
