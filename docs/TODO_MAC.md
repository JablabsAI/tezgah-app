# TODO(mac) — Mac'te ilk derlemede doğrulanacaklar

> **Cihaz testi 1 (2026-12-17): derlendi, açıldı; beyaz tezgahta raycast boş → bu turda düzeltildi**
> (2026-12-18: dokunma yedek zinciri existingPlaneGeometry → estimatedPlane → existingPlaneInfinite →
> hatırlanan tezgah yüksekliği → zemin + 0,90 m; "kitap/havlu koy" ipucu; gizli teşhis modu = üst rozete 2 sn bas).
> Derleme 3bcc352 ile geçtiği için aşağıdaki "Derleme" maddeleri büyük olasılıkla tamam: Xcode uyarılarına bakıp
> silin. Yeni derleme maddeleri: `existingPlaneInfinite`, `ARView.ray(through:)`, `ARView.DebugOptions`.

> **v4 turu (2026-12-19, cihaz testi 2 sonrası):** taş düz/dikişsiz (ortanca düzlem, en uzun kenara hizalı UV,
> mirrorRepeat), kenar bandı kapalı, back-face culling açık, gerçekçi fotoğraf (Core Image), kompakt "odak" ekranı.
> Yeni maddeler aşağıda "(v4)" ile işaretli. `swift test`: yeni `PhotoGeometryTests`, `ShadingMapTests`, PolygonBuilder +5.

> **v5 turu (2026-12-19, kapsam + teşhis görünümleri; derlenmedi):** delikler (SAM + "Hariç tut"), çoklu seçim
> birleşimi, köşe sürükleme, teşhis görünümleri (Maske / Kontur / Poligon / Oklüzyon kapalı), katalog `finish`,
> mipmap'li doku. Yeni maddeler "(v5)" ile işaretli; cihaz adımları `docs/REALISM_DIAGNOSIS.md` sonunda.
> `swift test`: yeni `CoverageV5Tests` (18 test).

> **QA düzeltme turu (2026-12-19, docs/QA_REPORT.md):** önce `bash tools/update.sh` (git pull + modeller + xcodegen),
> `Config/Local.xcconfig` (Team ID) → Run → teşhis modunun ilk satırı `sürüm <commit>` = `git rev-parse --short HEAD`.
> Yeni maddeler: git commit derleme fazı (`project.yml:74`), zemin bilinmezken kamera bandı (`AppConfig.swift:49`),
> `tools/fetch_models.sh` revizyon/weight.bin sha256 sabitleme (aşağıda "Proje / bundle").

Kod Windows'ta, derleyici olmadan yazıldı. Aşağıdaki her madde kodda `TODO(mac)` olarak işaretli.
Doğrulanınca maddeyi buradan ve koddan silin. Güncel liste: `python -I tools/static_check.py`
(Swift) + `grep -n "TODO(mac)" project.yml`.

## Derleme (compile) — ilk Run'dan önce

| Dosya:satır | Ne doğrulanmalı | Hata çıkarsa |
|---|---|---|
| `TezgahAR/AR/ARSessionManager.swift:118` | `scene.subscribe(...)` dönüşü `Cancellable?` (Combine) tipine atanıyor mu | Tipi `Combine.Cancellable?` yap |
| `TezgahAR/AR/CounterMeshFactory.swift:40` | (v4) `PhysicallyBasedMaterial.Clearcoat(floatLiteral:)` / `ClearcoatRoughness(floatLiteral:)` / `Specular(floatLiteral:)` derleniyor (Roughness/Metallic gibi; sampler ve Roughness 3bcc352'de derlendi) | `.init(scale: AppConfig.stoneClearcoat)` vb.; olmazsa üç satırı sil (taş yine görünür) |
| `TezgahAR/Catalog/CatalogStore.swift:70` | `TextureResource.load(contentsOf:)` iOS 18 SDK'da deprecation uyarısı (hata değil); JPEG sRGB renk olarak mı yükleniyor | Uyarı kabul. Renkler soluk/koyu görünürse `load(contentsOf:withName:options: .init(semantic: .color))` |
| `TezgahAR/Views/ARContainerView.swift:47` | `@MainActor` Coordinator, `makeCoordinator()` içinde sorunsuz oluşuyor mu (Xcode 16+ SDK'da UIViewRepresentable @MainActor) | Eski Xcode'da hata verirse `@MainActor`'ı kaldır |
| `TezgahAR/AR/SurfaceClassification.swift:10` | (v2-b) `ARPlaneAnchor.Classification` iOS 17 şekli: `.none(Status)` + Status `.notAvailable/.undetermined/.unknown`, `.wall/.floor/.ceiling/.table/.seat/.window/.door` | Case adı farklıysa SDK'daki adla değiştir; "`@unknown default` will never be executed" uyarısı çıkarsa o satırları sil |
| `TezgahAR/ML/SamSegmenter.swift:295` | (v3) `MLMultiArray.withUnsafeBytes(_:)` (iOS 15.4+) closure tek `UnsafeRawBufferPointer` alıyor mu | `array.dataPointer` ile aynı okuma (strides aynı) |
| `TezgahAR/AR/ARSessionManager.swift:329` | (düzeltme 1) `ARRaycastQuery.Target.existingPlaneInfinite` + `alignment: .horizontal` ile `arView.raycast(from:allowing:alignment:)` derleniyor (iOS 13+) | Yoksa o satırı listeden çıkar (zincir hatırlanan yüksekliğe geçer) |
| `TezgahAR/AR/ARSessionManager.swift:393` | (düzeltme 1) `ARView.ray(through:)` dönüşü `(origin: SIMD3<Float>, direction: SIMD3<Float>)?` (dünya uzayı) | İmza farklıysa `ray.0` / `ray.1` ya da `arView.session.currentFrame` + `PinholeCamera` ile ışın kur |
| `TezgahAR/AR/ARSessionManager.swift:289` | (düzeltme 1) `ARView.DebugOptions` `.showFeaturePoints / .showAnchorGeometry / .showAnchorOrigins / .showSceneUnderstanding` adları | Olmayan seçeneği çıkar |
| `TezgahAR/Catalog/CatalogStore.swift:75` | (v5) `TextureResource.CreateOptions(semantic: .color)` + `options.mipmapsMode = .allocateAndGenerateAll` + `TextureResource.load(contentsOf:withName:options:)` derleniyor | `AppConfig.textureExplicitMipmaps = false` (v4 yüklemesi) |
| `TezgahAR/Catalog/CatalogStore.swift:96` | (v5) `TextureResource.width / height / mipmapLevelCount` derleniyor | Log satırını sil |
| `TezgahAR/Views/ARContainerView.swift:74` | (v5) `@MainActor` Coordinator'ın `UIGestureRecognizerDelegate` uyumu (`gestureRecognizerShouldBegin`) hatasız (Swift 5 modunda en çok uyarı) | Uyarı kabul; hata olursa metoda `nonisolated` + `MainActor.assumeIsolated { ... }` |
| `TezgahAR/AR/ARSessionManager.swift:670` | (v5) `ARView.RenderOptions.disablePersonOcclusion` adı | Yoksa o iki satırı sil (oklüzyon A/B yalnız LiDAR sahne oklüzyonunu kapatır) |
| `TezgahAR/Capture/PhotoSaver.swift:25` | `performChanges` kapanışında UIImage yakalama — Sendable uyarısı (Swift 5 modunda sadece uyarı) | Uyarı kabul |

## Proje / bundle (`xcodegen` sonrası)

| Dosya:satır | Ne doğrulanmalı |
|---|---|
| `project.yml:32` | Derlenen `.app` içinde (Products > TezgahAR.app > Show Package Contents) `Brand/BrandConfig.json`, `Brand/logo.png`, `Catalog/catalog.json`, `Catalog/Textures/*.jpg` var mı (klasör referansı). Yoksa uygulama "Uygulama ayarları okunamadı" ekranı gösterir. |
| `project.yml:99` | Üretilen `Config/Info.plist`'te `NSCameraUsageDescription`, `NSPhotoLibraryAddUsageDescription`, `UILaunchScreen`, `CFBundleDisplayName = $(PRODUCT_DISPLAY_NAME)` var mı; uygulama tam ekran mı (siyah bant yok). Mikrofon anahtarı olmamalı. |

| `project.yml:74` | (QA-P1) Derlemeden sonra Products > TezgahAR.app > Show Package Contents > Info.plist: `TezgahGitCommit` = `git rev-parse --short HEAD` (kaydedilmemiş değişiklik varsa sonunda `+`); build log'da "TezgahGitCommit = …"; teşhis modunun ilk satırı aynı değer. XcodeGen `basedOnDependencyAnalysis` anahtarını tanıyor mu (Build Phases > "Git commit -> Info.plist" > "Based on dependency analysis" kapalı) | Değer `?` kalırsa faz Info.plist işlenmeden çalışmış: input file'ı koru, fazın en sonda olduğunu kontrol et. "Cycle" hatası: `inputFiles` satırını sil. Derleme asla kırılmamalı (script `exit 0`) |
| `tools/fetch_models.sh:19` | (QA-P4) Hugging Face revizyonunu commit sha'ya sabitle: `curl -s https://huggingface.co/api/models/apple/coreml-sam2.1-tiny` → `"sha"`; `REVISION` satırına yaz, script'i tekrar çalıştır (model.mlmodel hash'leri tutmalı) | Hash tutmazsa `main`'de kal, rapora yaz |
| `tools/fetch_models.sh:37` | (QA-P4) İlk indirmede "warning: no pinned sha256 for … weight.bin (computed: …)" satırlarındaki 3 değeri `expected_weight_sha` içine yaz | — |
| `Config/Brand.xcconfig` (son satır) | (QA-P3) `#include? "Local.xcconfig"` çalışıyor: `Config/Local.xcconfig`'te `DEVELOPMENT_TEAM` doluyken `xcodegen` sonrası Signing'de Team otomatik seçili | Yoksa Team'i elle seç; `#include?` yerine `#include` deneme (dosya yoksa hata verir) |
| `project.yml:51` | (v3, önce `bash tools/fetch_models.sh`) Üç `.mlpackage` TezgahAR > Build Phases > **Compile Sources**'ta mı (Copy Bundle Resources'ta DEĞİL); derlenen .app içinde `SAM2_1Tiny*.mlmodelc` var mı | Kaynaklarda görünüyorsa elle Compile Sources'a taşı / `buildPhase`'i düzelt; model yoksa buton görünmez (çökme yok) |

## Cihazda (davranış)

| Dosya:satır | Ne doğrulanmalı | Sorun varsa |
|---|---|---|
| `TezgahAR/Support/AppConfig.swift:163` | (v4) `faceCulling = .back` ile taş üstten görünüyor (üçgenler +y'den CCW = RealityKit ön yüzü) | Görünmüyorsa `stoneCullsBackFaces = false` (eski iki yüzlü çizim) ve rapora yaz (sarım kuralı ters) |
| `TezgahAR/AR/CounterMeshFactory.swift:55` | (v4) 60 cm'den büyük taşta (ör. Calisco Urban Grey) düz açık/koyu dikiş çizgisi ve köşegen "basamak/dağ" kırığı YOK; doku taş kenarına paralel; ışık tüm yüzeyde tek düze (iki üçgen farklı parlaklıkta değil) | Dikiş hâlâ varsa sampler `.mirrorRepeat` uygulanmıyor olabilir (Sampler init); kırık sürerse teşhis videosu |
| `TezgahAR/AR/ARSessionManager.swift:195` | (v4) Console "AR": her "video format" satırı `AVCaptureDeviceTypeBuiltInWideAngleCamera` (dünya takibinde ultra geniş/0,5x yok) | Ultra geniş format görünürse rapora yaz (ileride seçilebilir) |
| `TezgahAR/AR/ARSessionManager.swift:569` | (v4) `captureHighResolutionFrame` oturumun video formatını değiştirmeden çalışıyor; Console "Photo": `frame WxH highRes=true` ve 1920x1440'tan büyük | Hata verirse currentFrame kullanılır (sorun değil); `AppConfig.realisticPhotoHighResolution = false` |
| `TezgahAR/Capture/RealisticPhotoRenderer.swift:269` | (v4) Işık haritası ters değil: tezgaha koyu gölge / parlak pencere yansıması düşür, gerçekçi fotoğrafta taşta aynı yerde | Ters ise `mapImage`'da satırları ters çevir (ya da `CIImage(bitmapData:)` sonrası `.oriented(.downMirrored)`) |
| `TezgahAR/Capture/RealisticPhotoRenderer.swift:349` | (v4) Gerçekçi fotoğrafta taş çizilen tezgahın tam üstünde (kaymış/aynalı/bükülmüş değil), canlı AR'daki taşla aynı yer; dik (portre) görüntü; önce/sonra kaydırıcı hizalı | Ters/bükük ise CIPerspectiveTransform köşe eşlemesi (üst/alt çiftlerini değiştir); kaymışsa intrinsics ölçeği (`makeSamCapture`) |
| `TezgahAR/Support/AppConfig.swift:193` | (v4) Gerçekçi fotoğraf ışık aktarımı (gölge derinliği, parlama, gren, keskinlik) koyu ve açık taşta doğal; işlem süresi (Console "Photo": `realistic photo … ms`) < ~2 sn | `shadingSettings` (exponent, min/maxGain, highlight*), `photoGrain`, `photoStoneBlur`, `photoMaskFeather` |
| `TezgahAR/AR/ARSessionManager.swift:742` | Fotoğraf: `arView.snapshot` taşı içeriyor mu, siyah/ayna değil mi | — |
| `TezgahAR/Capture/RecordingManager.swift:36` | `stopRecording(withOutput:)` `.mp4` uzantısıyla oynatılabilir dosya yazıyor mu; Fotoğraflar'a ekleniyor mu | Uzantıyı `.mov` yap |
| `TezgahAR/AR/ARSessionManager.swift:142` | (v2-a) LiDAR'lı cihazda tezgahtaki eşyalar (kupa, şişe) taşın önünde mi; fotoğraf ve videoda da aynı occlusion var mı | Fotoğrafta yoksa `snapshot` yerine ekran görüntüsü yolu düşünülür (rapora yaz) |
| `TezgahAR/AR/ARSessionManager.swift:184` | (v2-a) El taşın önünde mi (people occlusion); LiDAR'lı cihazda oturum "unsupported configuration" hatası vermiyor mu (sceneDepth + personSegmentationWithDepth) | Hata verirse `AppConfig.occlusionEnabled` yolunda `.personSegmentationWithDepth`'i LiDAR'da ekleme |
| `TezgahAR/Support/AppConfig.swift:21` | (v2-a) `occlusionSurfaceOffset` 8 mm: taşta delik/titreme (LiDAR mesh'i ile z-fighting) yok mu, yüzeyle taş arasında göze batan boşluk yok mu; çizim çizgileri görünüyor mu | Delik varsa 10-12 mm'ye çıkar; boşluk göze batıyorsa 5 mm dene |
| `TezgahAR/AR/SurfaceClassification.swift:92` | (v2-b) LiDAR mesh oylaması tezgahta `.table`, zeminde `.floor` mu (geçici `print` ile bak); büyük mesh'te dokunma gecikmesi var mı | Yavaşsa uzak mesh anchor'larını atla; yanlış sonuçta `meshClassMinShare`'i yükselt ya da `isMeshClassificationActive`'i kapat |
| `TezgahAR/Flow/CounterViewModel.swift:211` | (v2-b) Zemine dokununca 2 sn "Bu zemin gibi görünüyor..." ipucu ve köşe konmuyor; tezgaha dokununca köşe konuyor; sınıflandırmasız cihazda yemek/sehpa masası zemin görüldükten sonra yükseklik ipucu veriyor; `.table` plane bulununca ilk ipucu "Tezgah bulundu, köşelerine dokun" | Tezgah yanlışlıkla reddediliyorsa `AppConfig.surfaceFilterEnabled = false` (hızlı çıkış) ya da yükseklik aralığını genişlet |
| `TezgahAR/ML/SamSegmenter.swift:188` | (v3) SAM girişi (1024x1024 BGRA) dik, aynalanmamış, renkler doğal mı (debug'da `buffer` Quick Look) | Yanlış yönse `orientation(forTurns:)` eşlemesini düzelt |
| `TezgahAR/ML/SamSegmenter.swift:233` | (v3) Prompt encoder Float32 `points`/`labels` kabul ediyor mu (model FLOAT16 tanımlı) | `MLMultiArray(..., dataType: .float16)` |
| `TezgahAR/AR/ARSessionManager.swift:523` | (v3) "Tek dokunuşla seç" → tezgaha dokun → 1 sn görünen maske tezgahın tam üstünde mi (dönmüş/aynalı değil) | `displayTransform` yorumu farklı: `SamFrameGeometry` (TezgahCore) eşlemesini kontrol et; `turns` dikeyde 1 olmalı |
| `TezgahAR/AR/ARSessionManager.swift:541` | (v3) Önerilen köşeler gerçek tezgah köşelerinde mi (kaymış/aynalı değil); Geri al/Sıfırla/Bitti normal çalışıyor mu | Aynalıysa `PinholeCamera.rayDirection` işaretleri |
| `TezgahAR/Support/AppConfig.swift:113` | (v3) `samMinScore` 0.6 ve diğer SAM eşikleri gerçek mutfaklarda makul mü (Console: "SAM decode ... scores", "SAM rejected: ...", süreler ms) | Eşikleri AppConfig'te ayarla |
| `TezgahAR/Support/AppConfig.swift:53` | (QA-1/2/3) Zemin görülmeden (teşhis: `zemin y: - (yok: …)`) beyaz tezgaha dokun: köşe tezgah kenarında (zeminde değil), adım `ok cameraBand` / `assumedHeight` / `cameraHeight`; zemine dokununca köşe yok ("zemin gibi" ya da kitap ipucu); dokunuş satırında `kamera altı=` tezgah için 0,15–0,90 arası; yemek masası/sehpa tezgah yüksekliği sayılmıyor; kamera üstündeki plane'ler (üst dolap altı) sayılmıyor (`+N kamera üstü`) | Gerçek tezgah reddediliyorsa `counterBelowCameraMin/Max`'ı genişlet; köşeler aşağıda/yukarıdaysa `assumedCameraAboveCounter` (0,45) |
| `TezgahAR/Support/AppConfig.swift:70` | (düzeltme 1) Beyaz tezgah, LiDAR'sız: dokunuşlar köşe veriyor; teşhis modunda "dokunuş" satırı hangi adımın kabul ettiğini gösteriyor (`infinitePlane` / `rememberedHeight` / `assumedHeight`); köşe noktaları tezgah kenarında (yükseklik doğru); ölçü kartında "yaklaşık" | Köşeler havada/çok aşağıda: teşhisteki zemin y / tezgah y'ye bak; `assumedCounterHeight` (0,90) ya da `fallbackMaxDistance` (4 m) ayarla. Zemine dokunuş da köşe veriyorsa `observedRejectionStopsChain` davranışı kontrol |
| `TezgahAR/Views/ARScreen.swift:80` | Kayıt sırasında uygulama arka plana alınınca video yine kaydediliyor mu | ReplayKit kendisi durduruyorsa: hata mesajı (toast) görünür; kabul ya da `RPScreenRecorderDelegate` ile ele al |

## Ayrıca elle kontrol (kodda işaret yok)

- (v5) Adımlar ve beklenen sonuçlar: `docs/REALISM_DIAGNOSIS.md` "Cihazda karşılaştırma". Özet: teşhis modunda
  Maske / Kontur / Poligon / Oklüzyon kapalı düğmeleri; ikinci "Seç" seçimi birleştiriyor (Geri al tek adımda
  geri alıyor); köşe sürüklenebiliyor; "Hariç tut" kırmızı delik çiziyor; taşta delikler boş (kamera görüntüsü).

- (v4) iPhone 11: köşe işaretlerken yalnız ince üst çubuk + tek satır düğme (Seç / Geri al / Sıfırla / Bitti); "Bitti"
  sonrası çekmece aşağı kaydırınca tek satıra iniyor, yukarı kaydırınca / dokununca açılıyor; ekranın çoğu kamera.
- (v4) Coaching bitince bir kez "Tezgahın tamamını görmek için bir adım geri çekil" (4 sn).
- (v4) "Fotoğraf" → "Gerçekçi fotoğraf hazırlanıyor…" → tam ekran önce/sonra; Kaydet (izin sorusu add-only), Paylaş
  (WhatsApp listede); Kapat. Modeller varsa tezgahtaki kupa/şişe taşın önünde kalıyor. Tezgahı kadraj dışına alıp
  Fotoğraf: eski ekran fotoğrafı + "tezgahı kadraja al" mesajı.
- (v4) Teşhis modu küçük ekranda 9 pt / en çok 14 satır.

- (düzeltme 1) Üst rozete (logo + ipucu) 2 sn basınca "Teşhis modu açık": sarı özellik noktaları, plane çerçeveleri,
  üstte 12 pt monospaced metin (LiDAR, sınıflandırma, takip, yatay plane listesi, zemin y, tezgah y, son dokunuş, SAM).
  Tekrar 2 sn → kapalı. Console'da kategori "AR": her dokunuş tek satır (adımlar + sonuç).
- (düzeltme 1) Coaching bittikten ~8 sn sonra tezgah yüksekliğinde yüzey yoksa ya da 2 kez üst üste "Yüzey bulunamadı"
  olursa "Beyaz veya parlak tezgahlarda üzerine bir kitap…" ipucu; "Sıfırla" hatırlanan tezgah yüksekliğini siler.
- (düzeltme 1) `swift test`: yeni `CounterHeightTests` (15 test) yeşil.
- (QA turu) `swift test`: `CounterHeightTests` (+9), `SurfaceFilterTests` (+6), `PolygonBuilderTests` (+1),
  `ModelDecodingTests` (+3, 1 değişti) yeşil.
- (QA-4/6) Kitap ipucu tezgah bulununca kayboluyor; "Yüzey bulunamadı"da uyarı titreşimi; aynı uyarı tekrar gelince süre baştan.
- (QA-5) Sadece sonsuz plane (zemin) reddedildiyse "zemin gibi" değil "bulunamadı"/kitap ipucu.
- (QA-8) Papyon (çapraz) çizip "Bitti": "Çizgiler kesişiyor…" mesajı.
- (QA-9) `catalog.json`'da bir ürünü bozunca (ör. `texture` sil) diğerleri görünüyor; Console "Catalog" kategorisinde atlanan ürün satırı.

- İlk açılış: kamera izni sorusu Türkçe metinle; reddedilince "Kamera izni gerekli" ekranı + "Ayarları Aç".
- AR rehberi (coaching) görünürken alt panel gizli; bitince "Tezgahın bir köşesine dokun".
- L ve U çizim; çizgiler kesişince Türkçe uyarı; "Geri al" taş yerleştikten sonra çizime döner.
- Taş değiştirince AR oturumu kesilmeden malzeme değişir; doku ölçeği (60 cm) gerçekçi mi.
- Kenar etiketleri doğru kenarların üstünde mi (ARView ve SwiftUI aynı tam ekran koordinatlarında).
- LiDAR'lı ve LiDAR'sız cihazda "yaklaşık" etiketi.
- (v2) LiDAR'sız cihazda uygulama occlusion olmadan sorunsuz açılıyor; LiDAR'lı cihazda taş değiştirme/geri al occlusion'la bozulmuyor.
- (v2) `swift test`: yeni `SurfaceFilterTests` (14 test) yeşil.
- Fotoğraf: add-only izin sorusu; reddedilince uyarı + paylaş menüsü yine açılır.
- WhatsApp: `BrandConfig.json`'a gerçek numara girilince wa.me açılıyor, mesaj Türkçe karakterlerle doğru.
- `swift test` (Packages/TezgahCore) ve Xcode'da ⌘U (simülatör) yeşil.
- (v3) `swift test`: yeni `SamMaskOpsTests`, `SamCoordsTests`, `SamPipelineTests` yeşil.
- (v3, QA-P2 ile değişti) Modeller OLMADAN proje DERLENMEZ ("Build input file cannot be found: …mlpackage"): modeller zorunlu
  (`tools/update.sh`). Modeller var ama yüklenemezse uygulamada "Tek dokunuşla seç" görünmüyor (çökme yok).
- (v3) Modellerle: buton yüzey bulununca aktif; "Vazgeç" her aşamada çalışıyor; algılama süreleri (Console, kategori SAM):
  hazırlama / encode / decode / kontur / toplam ms — ilk çağrıda model yükleme süresi ayrı satırda.
- (v3) Zemine dokununca SAM başlamıyor, yüzey ipucu çıkıyor ve dokunuş bekleniyor.
