# TODO(mac) — Mac'te ilk derlemede doğrulanacaklar

> **Cihaz testi 1 (2026-12-17): derlendi, açıldı; beyaz tezgahta raycast boş → bu turda düzeltildi**
> (2026-12-18: dokunma yedek zinciri existingPlaneGeometry → estimatedPlane → existingPlaneInfinite →
> hatırlanan tezgah yüksekliği → zemin + 0,90 m; "kitap/havlu koy" ipucu; gizli teşhis modu = üst rozete 2 sn bas).
> Derleme 3bcc352 ile geçtiği için aşağıdaki "Derleme" maddeleri büyük olasılıkla tamam: Xcode uyarılarına bakıp
> silin. Yeni derleme maddeleri: `existingPlaneInfinite`, `ARView.ray(through:)`, `ARView.DebugOptions`.

Kod Windows'ta, derleyici olmadan yazıldı. Aşağıdaki her madde kodda `TODO(mac)` olarak işaretli.
Doğrulanınca maddeyi buradan ve koddan silin. Güncel liste: `python -I tools/static_check.py`
(Swift) + `grep -n "TODO(mac)" project.yml`.

## Derleme (compile) — ilk Run'dan önce

| Dosya:satır | Ne doğrulanmalı | Hata çıkarsa |
|---|---|---|
| `TezgahAR/AR/ARSessionManager.swift:85` | `scene.subscribe(...)` dönüşü `Cancellable?` (Combine) tipine atanıyor mu | Tipi `Combine.Cancellable?` yap |
| `TezgahAR/AR/CounterMeshFactory.swift:27` | `MaterialParameters.Texture(texture, sampler:)` ve `MaterialParameters.Texture.Sampler(MTLSamplerDescriptor)` imzaları | Sampler'sız `MaterialParameters.Texture(texture)` ile derle; tekrar (repeat) davranışını cihazda kontrol et |
| `TezgahAR/AR/CounterMeshFactory.swift:36` | `Roughness(floatLiteral:)` / `Metallic(floatLiteral:)` Float değişkeni kabul ediyor mu | `.init(scale: AppConfig.stoneRoughness)` / `.init(scale: 0)` |
| `TezgahAR/Catalog/CatalogStore.swift:61` | `TextureResource.load(contentsOf:)` iOS 18 SDK'da deprecation uyarısı (hata değil); JPEG sRGB renk olarak mı yükleniyor | Uyarı kabul. Renkler soluk/koyu görünürse `load(contentsOf:withName:options: .init(semantic: .color))` |
| `TezgahAR/Views/ARContainerView.swift:35` | `@MainActor` Coordinator, `makeCoordinator()` içinde sorunsuz oluşuyor mu (Xcode 16+ SDK'da UIViewRepresentable @MainActor) | Eski Xcode'da hata verirse `@MainActor`'ı kaldır |
| `TezgahAR/AR/SurfaceClassification.swift:10` | (v2-b) `ARPlaneAnchor.Classification` iOS 17 şekli: `.none(Status)` + Status `.notAvailable/.undetermined/.unknown`, `.wall/.floor/.ceiling/.table/.seat/.window/.door` | Case adı farklıysa SDK'daki adla değiştir; "`@unknown default` will never be executed" uyarısı çıkarsa o satırları sil |
| `TezgahAR/ML/SamSegmenter.swift:295` | (v3) `MLMultiArray.withUnsafeBytes(_:)` (iOS 15.4+) closure tek `UnsafeRawBufferPointer` alıyor mu | `array.dataPointer` ile aynı okuma (strides aynı) |
| `TezgahAR/AR/ARSessionManager.swift:272` | (düzeltme 1) `ARRaycastQuery.Target.existingPlaneInfinite` + `alignment: .horizontal` ile `arView.raycast(from:allowing:alignment:)` derleniyor (iOS 13+) | Yoksa o satırı listeden çıkar (zincir hatırlanan yüksekliğe geçer) |
| `TezgahAR/AR/ARSessionManager.swift:320` | (düzeltme 1) `ARView.ray(through:)` dönüşü `(origin: SIMD3<Float>, direction: SIMD3<Float>)?` (dünya uzayı) | İmza farklıysa `ray.0` / `ray.1` ya da `arView.session.currentFrame` + `PinholeCamera` ile ışın kur |
| `TezgahAR/AR/ARSessionManager.swift:232` | (düzeltme 1) `ARView.DebugOptions` `.showFeaturePoints / .showAnchorGeometry / .showAnchorOrigins / .showSceneUnderstanding` adları | Olmayan seçeneği çıkar |
| `TezgahAR/Capture/PhotoSaver.swift:25` | `performChanges` kapanışında UIImage yakalama — Sendable uyarısı (Swift 5 modunda sadece uyarı) | Uyarı kabul |

## Proje / bundle (`xcodegen` sonrası)

| Dosya:satır | Ne doğrulanmalı |
|---|---|
| `project.yml:32` | Derlenen `.app` içinde (Products > TezgahAR.app > Show Package Contents) `Brand/BrandConfig.json`, `Brand/logo.png`, `Catalog/catalog.json`, `Catalog/Textures/*.jpg` var mı (klasör referansı). Yoksa uygulama "Uygulama ayarları okunamadı" ekranı gösterir. |
| `project.yml:66` | Üretilen `Config/Info.plist`'te `NSCameraUsageDescription`, `NSPhotoLibraryAddUsageDescription`, `UILaunchScreen`, `CFBundleDisplayName = $(PRODUCT_DISPLAY_NAME)` var mı; uygulama tam ekran mı (siyah bant yok). Mikrofon anahtarı olmamalı. |

| `project.yml:48` | (v3, önce `bash tools/fetch_models.sh`) Üç `.mlpackage` TezgahAR > Build Phases > **Compile Sources**'ta mı (Copy Bundle Resources'ta DEĞİL); derlenen .app içinde `SAM2_1Tiny*.mlmodelc` var mı | Kaynaklarda görünüyorsa elle Compile Sources'a taşı / `buildPhase`'i düzelt; model yoksa buton görünmez (çökme yok) |

## Cihazda (davranış)

| Dosya:satır | Ne doğrulanmalı | Sorun varsa |
|---|---|---|
| `TezgahAR/AR/CounterMeshFactory.swift:17` | Taş yüzeyi üstten görünüyor mu (üçgen yönü / backface culling); ön kenar bandı dışarıdan görünüyor mu | `TezgahCore/PolygonBuilder.swift` `MeshData.appendTriangle` içinde `>= 0` koşulunu `< 0` yap (yön ters çevrilir); testlerdeki `assertFacesMatchNormals` beklentisini de çevir |
| `TezgahAR/AR/ARSessionManager.swift:549` | Fotoğraf: `arView.snapshot` taşı içeriyor mu, siyah/ayna değil mi | — |
| `TezgahAR/Capture/RecordingManager.swift:36` | `stopRecording(withOutput:)` `.mp4` uzantısıyla oynatılabilir dosya yazıyor mu; Fotoğraflar'a ekleniyor mu | Uzantıyı `.mov` yap |
| `TezgahAR/AR/ARSessionManager.swift:109` | (v2-a) LiDAR'lı cihazda tezgahtaki eşyalar (kupa, şişe) taşın önünde mi; fotoğraf ve videoda da aynı occlusion var mı | Fotoğrafta yoksa `snapshot` yerine ekran görüntüsü yolu düşünülür (rapora yaz) |
| `TezgahAR/AR/ARSessionManager.swift:151` | (v2-a) El taşın önünde mi (people occlusion); LiDAR'lı cihazda oturum "unsupported configuration" hatası vermiyor mu (sceneDepth + personSegmentationWithDepth) | Hata verirse `AppConfig.occlusionEnabled` yolunda `.personSegmentationWithDepth`'i LiDAR'da ekleme |
| `TezgahAR/Support/AppConfig.swift:21` | (v2-a) `occlusionSurfaceOffset` 8 mm: taşta delik/titreme (LiDAR mesh'i ile z-fighting) yok mu, yüzeyle taş arasında göze batan boşluk yok mu; çizim çizgileri görünüyor mu | Delik varsa 10-12 mm'ye çıkar; boşluk göze batıyorsa 5 mm dene |
| `TezgahAR/AR/SurfaceClassification.swift:102` | (v2-b) LiDAR mesh oylaması tezgahta `.table`, zeminde `.floor` mu (geçici `print` ile bak); büyük mesh'te dokunma gecikmesi var mı | Yavaşsa uzak mesh anchor'larını atla; yanlış sonuçta `meshClassMinShare`'i yükselt ya da `isMeshClassificationActive`'i kapat |
| `TezgahAR/Flow/CounterViewModel.swift:160` | (v2-b) Zemine dokununca 2 sn "Bu zemin gibi görünüyor..." ipucu ve köşe konmuyor; tezgaha dokununca köşe konuyor; sınıflandırmasız cihazda yemek/sehpa masası zemin görüldükten sonra yükseklik ipucu veriyor; `.table` plane bulununca ilk ipucu "Tezgah bulundu, köşelerine dokun" | Tezgah yanlışlıkla reddediliyorsa `AppConfig.surfaceFilterEnabled = false` (hızlı çıkış) ya da yükseklik aralığını genişlet |
| `TezgahAR/ML/SamSegmenter.swift:188` | (v3) SAM girişi (1024x1024 BGRA) dik, aynalanmamış, renkler doğal mı (debug'da `buffer` Quick Look) | Yanlış yönse `orientation(forTurns:)` eşlemesini düzelt |
| `TezgahAR/ML/SamSegmenter.swift:233` | (v3) Prompt encoder Float32 `points`/`labels` kabul ediyor mu (model FLOAT16 tanımlı) | `MLMultiArray(..., dataType: .float16)` |
| `TezgahAR/AR/ARSessionManager.swift:413` | (v3) "Tek dokunuşla seç" → tezgaha dokun → 1 sn görünen maske tezgahın tam üstünde mi (dönmüş/aynalı değil) | `displayTransform` yorumu farklı: `SamFrameGeometry` (TezgahCore) eşlemesini kontrol et; `turns` dikeyde 1 olmalı |
| `TezgahAR/AR/ARSessionManager.swift:431` | (v3) Önerilen köşeler gerçek tezgah köşelerinde mi (kaymış/aynalı değil); Geri al/Sıfırla/Bitti normal çalışıyor mu | Aynalıysa `PinholeCamera.rayDirection` işaretleri |
| `TezgahAR/Support/AppConfig.swift:94` | (v3) `samMinScore` 0.6 ve diğer SAM eşikleri gerçek mutfaklarda makul mü (Console: "SAM decode ... scores", "SAM rejected: ...", süreler ms) | Eşikleri AppConfig'te ayarla |
| `TezgahAR/Support/AppConfig.swift:58` | (düzeltme 1) Beyaz tezgah, LiDAR'sız: dokunuşlar köşe veriyor; teşhis modunda "dokunuş" satırı hangi adımın kabul ettiğini gösteriyor (`infinitePlane` / `rememberedHeight` / `assumedHeight`); köşe noktaları tezgah kenarında (yükseklik doğru); ölçü kartında "yaklaşık" | Köşeler havada/çok aşağıda: teşhisteki zemin y / tezgah y'ye bak; `assumedCounterHeight` (0,90) ya da `fallbackMaxDistance` (4 m) ayarla. Zemine dokunuş da köşe veriyorsa `observedRejectionStopsChain` davranışı kontrol |
| `TezgahAR/Views/ARScreen.swift:53` | Kayıt sırasında uygulama arka plana alınınca video yine kaydediliyor mu | ReplayKit kendisi durduruyorsa: hata mesajı (toast) görünür; kabul ya da `RPScreenRecorderDelegate` ile ele al |

## Ayrıca elle kontrol (kodda işaret yok)

- (düzeltme 1) Üst rozete (logo + ipucu) 2 sn basınca "Teşhis modu açık": sarı özellik noktaları, plane çerçeveleri,
  üstte 12 pt monospaced metin (LiDAR, sınıflandırma, takip, yatay plane listesi, zemin y, tezgah y, son dokunuş, SAM).
  Tekrar 2 sn → kapalı. Console'da kategori "AR": her dokunuş tek satır (adımlar + sonuç).
- (düzeltme 1) Coaching bittikten ~8 sn sonra tezgah yüksekliğinde yüzey yoksa ya da 2 kez üst üste "Yüzey bulunamadı"
  olursa "Beyaz veya parlak tezgahlarda üzerine bir kitap…" ipucu; "Sıfırla" hatırlanan tezgah yüksekliğini siler.
- (düzeltme 1) `swift test`: yeni `CounterHeightTests` (15 test) yeşil.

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
- (v3) Modeller OLMADAN (fetch çalıştırılmadan) `xcodegen` + derleme hatasız; uygulamada "Tek dokunuşla seç" görünmüyor.
- (v3) Modellerle: buton yüzey bulununca aktif; "Vazgeç" her aşamada çalışıyor; algılama süreleri (Console, kategori SAM):
  hazırlama / encode / decode / kontur / toplam ms — ilk çağrıda model yükleme süresi ayrı satırda.
- (v3) Zemine dokununca SAM başlamıyor, yüzey ipucu çıkıyor ve dokunuş bekleniyor.
