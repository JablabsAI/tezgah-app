# SAM 2.1 Tiny (Core ML) — v3 için model özeti

Kaynak: Hugging Face `apple/coreml-sam2.1-tiny` (Apache-2.0), Meta SAM 2.1 Tiny'nin Apple Core ML dönüşümü (FLOAT16).
Dosyalar (toplam ~80 MB, git'e GİRMEZ; Mac'te `tools/fetch_models.sh` indirir → `Resources/ML/`):
- `SAM2_1TinyImageEncoderFLOAT16.mlpackage` (weight.bin 67 MB)
- `SAM2_1TinyPromptEncoderFLOAT16.mlpackage` (2 MB)
- `SAM2_1TinyMaskDecoderFLOAT16.mlpackage` (10 MB)
İndirme URL kalıbı: `https://huggingface.co/apple/coreml-sam2.1-tiny/resolve/main/<paket>/<yol>`; her paketin içinde
`Manifest.json`, `Data/com.apple.CoreML/model.mlmodel`, `Data/com.apple.CoreML/weights/weight.bin`.
model.mlmodel sha256: ImageEncoder 6cbc5030…2cce7, PromptEncoder 3a83c167…241fa3, MaskDecoder 4601f302…677577
(tam değerler: `D:\tezgah-app\models\sam21-tiny-spec\`).

## Giriş / çıkışlar (model.mlmodel'den okundu, specVersion 8)
ImageEncoder
- IN  `image` Image 1024x1024 RGB (CVPixelBuffer; normalizasyon modelin içinde)
- OUT `image_embedding` [1,256,64,64], `feats_s0` [1,32,256,256], `feats_s1` [1,64,128,128] (FLOAT16)
PromptEncoder
- IN  `points` [1,N,2] (N 1..16), `labels` [1,N] (FLOAT16 tanımlı)
- OUT `sparse_embeddings` [1,N+1?,256], `dense_embeddings` [1,256,64,64]
MaskDecoder
- IN  `image_embedding`, `sparse_embedding` [1,2,256] (enumerated shapes), `dense_embedding`, `feats_s0`, `feats_s1`
- OUT `low_res_masks` [1,3,256,256] (logit), `scores` [1,3]
Not: encoder çıkışı `sparse_embeddings` (çoğul) → decoder girişi `sparse_embedding` (tekil); isimler farklı.

## Resmi örnek uygulamanın yaptığı (huggingface/sam2-studio, Apache-2.0, SAM2.swift)
- Görüntü: 1024x1024'e **gerilerek** (en-boy korunmadan, pad yok) çizilir, 32ARGB pixel buffer; Swift'te normalizasyon yok.
- `MLModelConfiguration.computeUnits = .cpuAndGPU` (üç modelde aynı).
- Noktalar: **1024 uzayında piksel** (gerilmiş görüntüye göre): x' = x/genişlik*1024, y' = y/yükseklik*1024.
  Etiket: 1 = ön plan, 0 = arka plan, 2/3 = kutu köşeleri. Örnek uygulama points'i Float32, labels'ı Int32 MLMultiArray
  ile veriyor (model FLOAT16 bekliyor; Core ML dönüştürüyor) — biz ikisini de Float32 verelim, TODO(mac).
- Tek nokta (label 1) → decoder `sparse_embedding` [1,2,256] ile uyumlu (tek nokta + iç dolgu).
- Maske seçimi: 3 maskeden `scores` en yüksek olan. Sigmoid yok; eşik logit 0.
- 256x256 maske orijinal görüntü boyutuna **gerilerek** büyütülür (görüntü de gerildiği için koordinatlar doğrusal).

## Bizim uygulamada
- Model sınıfı üretimine BAĞIMLI OLMA (modeller fetch edilmemişse Xcode sınıf üretmez → derleme hatası). Bunun yerine
  `MLModel(contentsOf:)` + `MLDictionaryFeatureProvider` + feature isimleri (yukarıdaki string'ler). Xcode .mlpackage'ı
  bundle'da `.mlmodelc` olarak derler: `Bundle.main.url(forResource: "SAM2_1TinyImageEncoderFLOAT16", withExtension: "mlmodelc")`.
  Bulunamazsa "Tek dokunuşla seç" gizlenir, çökme yok.
- project.yml: `Resources/ML` kaynak olarak `optional: true` (klasör yoksa xcodegen hata vermesin); .mlpackage'lar
  derleme kaynağı olmalı (resource olarak kopyalanırsa derlenmez!) — TODO(mac) ile doğrulat.
- Kamera karesi: `ARFrame.capturedImage` (YCbCr, sensör yönünde yatay) → ekran yönüne döndür (dikey uygulama: .right) →
  1024x1024'e ger (CIImage + CIContext, ya da vImage) → CVPixelBuffer 32BGRA/32ARGB. Dokunma noktası: ekran (view) →
  görüntü koordinatı dönüşümü `frame.displayTransform(for:viewportSize:)` tersini kullan; saf matematik TezgahCore'da testli.
- Maske → en büyük bağlı bileşen (dokunma noktasını içeren) → delik doldurma → kontur → Douglas-Peucker → 4..12 köşe →
  her köşe için görüntü→view noktası → `arView.ray(through:)` / raycast ya da plane denklemiyle ışın kesişimi (o karenin
  kamerası) → köşeler. Android referansı: `tezgah-ar-android/app/src/main/java/com/tezgah/ar/sam/MaskOps.kt`, `SamCoords.kt`.
