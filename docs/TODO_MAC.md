# TODO(mac) — Mac'te ilk derlemede doğrulanacaklar

Kod Windows'ta, derleyici olmadan yazıldı. Aşağıdaki her madde kodda `TODO(mac)` olarak işaretli.
Doğrulanınca maddeyi buradan ve koddan silin. Güncel liste: `python -I tools/static_check.py`
(Swift) + `grep -n "TODO(mac)" project.yml`.

## Derleme (compile) — ilk Run'dan önce

| Dosya:satır | Ne doğrulanmalı | Hata çıkarsa |
|---|---|---|
| `TezgahAR/AR/ARSessionManager.swift:31` | `scene.subscribe(...)` dönüşü `Cancellable?` (Combine) tipine atanıyor mu | Tipi `Combine.Cancellable?` yap |
| `TezgahAR/AR/CounterMeshFactory.swift:27` | `MaterialParameters.Texture(texture, sampler:)` ve `MaterialParameters.Texture.Sampler(MTLSamplerDescriptor)` imzaları | Sampler'sız `MaterialParameters.Texture(texture)` ile derle; tekrar (repeat) davranışını cihazda kontrol et |
| `TezgahAR/AR/CounterMeshFactory.swift:36` | `Roughness(floatLiteral:)` / `Metallic(floatLiteral:)` Float değişkeni kabul ediyor mu | `.init(scale: AppConfig.stoneRoughness)` / `.init(scale: 0)` |
| `TezgahAR/Catalog/CatalogStore.swift:61` | `TextureResource.load(contentsOf:)` iOS 18 SDK'da deprecation uyarısı (hata değil); JPEG sRGB renk olarak mı yükleniyor | Uyarı kabul. Renkler soluk/koyu görünürse `load(contentsOf:withName:options: .init(semantic: .color))` |
| `TezgahAR/Views/ARContainerView.swift:35` | `@MainActor` Coordinator, `makeCoordinator()` içinde sorunsuz oluşuyor mu (Xcode 16+ SDK'da UIViewRepresentable @MainActor) | Eski Xcode'da hata verirse `@MainActor`'ı kaldır |
| `TezgahAR/Capture/PhotoSaver.swift:25` | `performChanges` kapanışında UIImage yakalama — Sendable uyarısı (Swift 5 modunda sadece uyarı) | Uyarı kabul |

## Proje / bundle (`xcodegen` sonrası)

| Dosya:satır | Ne doğrulanmalı |
|---|---|
| `project.yml:32` | Derlenen `.app` içinde (Products > TezgahAR.app > Show Package Contents) `Brand/BrandConfig.json`, `Brand/logo.png`, `Catalog/catalog.json`, `Catalog/Textures/*.jpg` var mı (klasör referansı). Yoksa uygulama "Uygulama ayarları okunamadı" ekranı gösterir. |
| `project.yml:46` | Üretilen `Config/Info.plist`'te `NSCameraUsageDescription`, `NSPhotoLibraryAddUsageDescription`, `UILaunchScreen`, `CFBundleDisplayName = $(PRODUCT_DISPLAY_NAME)` var mı; uygulama tam ekran mı (siyah bant yok). Mikrofon anahtarı olmamalı. |

## Cihazda (davranış)

| Dosya:satır | Ne doğrulanmalı | Sorun varsa |
|---|---|---|
| `TezgahAR/AR/CounterMeshFactory.swift:17` | Taş yüzeyi üstten görünüyor mu (üçgen yönü / backface culling); ön kenar bandı dışarıdan görünüyor mu | `TezgahCore/PolygonBuilder.swift` `MeshData.appendTriangle` içinde `>= 0` koşulunu `< 0` yap (yön ters çevrilir); testlerdeki `assertFacesMatchNormals` beklentisini de çevir |
| `TezgahAR/AR/ARSessionManager.swift:212` | Fotoğraf: `arView.snapshot` taşı içeriyor mu, siyah/ayna değil mi | — |
| `TezgahAR/Capture/RecordingManager.swift:36` | `stopRecording(withOutput:)` `.mp4` uzantısıyla oynatılabilir dosya yazıyor mu; Fotoğraflar'a ekleniyor mu | Uzantıyı `.mov` yap |
| `TezgahAR/Views/ARScreen.swift:44` | Kayıt sırasında uygulama arka plana alınınca video yine kaydediliyor mu | ReplayKit kendisi durduruyorsa: hata mesajı (toast) görünür; kabul ya da `RPScreenRecorderDelegate` ile ele al |

## Ayrıca elle kontrol (kodda işaret yok)

- İlk açılış: kamera izni sorusu Türkçe metinle; reddedilince "Kamera izni gerekli" ekranı + "Ayarları Aç".
- AR rehberi (coaching) görünürken alt panel gizli; bitince "Tezgahın bir köşesine dokun".
- L ve U çizim; çizgiler kesişince Türkçe uyarı; "Geri al" taş yerleştikten sonra çizime döner.
- Taş değiştirince AR oturumu kesilmeden malzeme değişir; doku ölçeği (60 cm) gerçekçi mi.
- Kenar etiketleri doğru kenarların üstünde mi (ARView ve SwiftUI aynı tam ekran koordinatlarında).
- LiDAR'lı ve LiDAR'sız cihazda "yaklaşık" etiketi.
- Fotoğraf: add-only izin sorusu; reddedilince uyarı + paylaş menüsü yine açılır.
- WhatsApp: `BrandConfig.json`'a gerçek numara girilince wa.me açılıyor, mesaj Türkçe karakterlerle doğru.
- `swift test` (Packages/TezgahCore) ve Xcode'da ⌘U (simülatör) yeşil.
