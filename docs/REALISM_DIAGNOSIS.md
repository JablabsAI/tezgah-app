# Gerçekçilik ve kapsam teşhisi (v5, 2026-12-19)

Kaynak: kod (fb924d0 = v4 + bu turun değişiklikleri; satır numaraları bu turun sonundaki koddan) ve cihaz karesi
`D:\tezgah-app\test-videos\2026-12-19\sheet.png` (iPhone 11, LiDAR yok, **v3 derlemesi 035c392b**: her kenarda 2 cm
bant vardı). Cihazda derleme/çalıştırma YAPILMADI (Windows; Swift derleyicisi yok). "Doğrulandı" = kodda okunarak
kanıtlandı; cihaz davranışı değil. "Hipotez" = cihazda aşağıdaki testle ayırt edilecek.

Hedef: tezgahın üstüne ayrı bir levha koymak değil, mevcut tezgahın malzemesini değişmiş göstermek.

## 1. Ürün sahibinin ön incelemesi

| İddia | Durum | Kanıt |
|---|---|---|
| `CounterViewModel.finish()` seçilen noktalardan tek düz poligon oluşturuyor | **Doğrulandı** | `Flow/CounterViewModel.swift:627-631`: köşelerin ortanca y'si (`PolygonBuilder.planeHeight`) tek yatay düzlem, `projectToHorizontalPlane` ile 2D; v4'te delik yoktu (v5: `holes:` eklendi, `:632-640`). |
| `PolygonBuilder.buildCounter` üst yüz + kameraya bakan ön bant üretiyor | **Doğrulandı (yetenek), v4'te bant kapalı** | `Packages/TezgahCore/Sources/TezgahCore/PolygonBuilder.swift:510-584`: üst yüz + `frontEdges` (kameraya bakan kenarlar) için dikey bant, ancak yalnız `bandHeight > 0` ise (`:546`). Uygulama `bandHeight = frontBandEnabled ? 0.02 : 0` (`CounterViewModel.swift:714`), `AppConfig.frontBandEnabled = false` (`Support/AppConfig.swift:26`). Videodaki 2 cm bant v3 derlemesine ait. |
| SamPipeline/MaskOps dokunulan bağlı bölgenin konturunu sadeleştiriyor (delikleri/ayrı bölgeleri kaybediyor) | **Doğrulandı** | `MaskOps.swift:342-369` `extract`: eşik → dokunulana en yakın TEK 4-bağlı bileşen (`component(of:nearX:)`) → `fillHoles` (`:363`, tüm delikler doldurulur) → dış kontur → Douglas-Peucker `simplifyToRange` 4…12 köşe (`:368`, `AppConfig.swift:121-122`). Diğer bileşenler ve delikler atılıyordu. v5: delikler isteğe bağlı korunur (`holeMinCells`), bileşen/delik sayısı ve kontur/maske oranı raporlanır. |

## 2. "Eklenmiş nesne" görünümü — nedenler

| # | Neden | Etiket | Kanıt / test |
|---|---|---|---|
| G1 | Taş ayrı bir yüzey olarak düzlemin **+2 mm** (LiDAR'da **+8 mm**) üstünde çiziliyor | Doğrulandı | `AppConfig.swift:16,22`, `CounterViewModel.swift:712`, `ARSessionManager.swift` `surfaceOffset`. Görsel etkisi (fark edilir mi) cihazda: Poligon görünümüyle kenar karşılaştırması. |
| G2 | v3'te her kenarda 2 cm dikey bant ("levha" görünümünün ana kaynağı karede) | Doğrulandı (v3) / v4'te kapalı | Yukarı, `AppConfig.swift:26`. |
| G3 | Delik yok: lavabo, ocak, tezgah üstündeki eşyalar taşın altında kalıyor | Doğrulandı (v4) | `MaskOps.swift:363` fillHoles; `buildCounter` v4'te tek dış çokgen. v5'te düzeltildi (bayraklı). |
| G4 | LiDAR'sız cihazda oklüzyon yok (eşyalar taşın arkasında kalır) | Doğrulandı | `ARSessionManager.swift:127` (`isSceneOcclusionActive = lidar && …`). People occlusion A12+ için açık (`:187`). |
| G5 | Işık yalnız RealityKit IBL (`environmentTexturing = .automatic`, `ARSessionManager.swift:173`); `isLightEstimationEnabled` ayarlanmıyor → ARKit varsayılanı (açık); `renderOptions` v4'te hiç ayarlanmıyordu → AR ortam ışığı ve kamera greni açık. `lightEstimate` canlı görüntüde kodda kullanılmıyor (yalnız fotoğraf, `CounterViewModel.swift` `makeRealisticPhoto`) | Doğrulandı (kod) | Etkisi **hipotez**: IBL küp haritasının gerçek tezgahtaki yerel gölge/yansımayı taşımadığı varsayımı cihazda bir eşya gölgesi + pencere yansıması ile kontrol edilmeli. Garanti yok. |
| G6 | PBR değerleri: roughness 0,4, clearcoat 0,15 (clearcoat roughness 0,15), specular 0,5, metallic 0 — tüm taşlarda aynı | Doğrulandı | `TezgahCore/StoneFinish.swift` `v4Default`, `AR/CounterMeshFactory.swift:27-50`. v5: katalog `finish` (cilalı 0,25/0,35, mat 0,55/0, deri 0,7/0). |
| G7 | Doku çözünürlüğü düşük | Doğrulandı (ölçüm) | Demo dokular (60 cm kare): calisco/silestone 1012 px = **1,69 px/mm**; coante 692–702 px = **1,15–1,17**; belenco 498 px = **0,83**; çimstone 473 px = **0,79**. Gereken (tahmin, hipotez): ekran odak ≈ 930 px (iPhone 11) / ≈ 1500 px (17 Pro Max) → 0,5 m'de 1,9 / 3,0 px/mm. Yakında bulanıklık beklenir. Filtre: mirrorRepeat, linear/linear/mip linear, anizotropi 8 (`CounterMeshFactory.swift:57-66`); v4'te mipmap üretimi `TextureResource.load` varsayılanına bırakılmıştı (belirsiz) → v5 açıkça `.allocateAndGenerateAll` (`Catalog/CatalogStore.swift:73-82`), Console'a px/mm + mip sayısı yazılır. |
| G8 | Sert kenar, kameradan keskin/temiz yüzey | Hipotez | Cihazda: Poligon görünümü + yakın çekim; ölçüt kenar 1 px mi, gren farkı göze batıyor mu. |

## 3. Videodaki KISMİ KAPLAMA — olasılıklar ayrı ayrı (kesin neden kanıtlanmadı)

Karede (v3) taş tezgahın orta bölümünde dikdörtgen. Seçim yöntemi (SAM mı elle mi) videodan bilinmiyor.

| | Olasılık | Koddaki durum | Ayırt edici cihaz testi (teşhis modu açık) |
|---|---|---|---|
| (a) | Ham SAM maskesi tezgahın sadece bir kısmını kapsıyor | Mümkün: tek kare, tek istem noktası; `samMaxMaskFraction 0,85` (`AppConfig.swift:125`) | "Maske" düğmesi: sarı = ham maske (tüm bileşenler). Sarı tezgahın tamamını kaplamıyorsa neden (a). Teşhis satırı `maske hücre`, `bileşen` > 1 ise tezgah birden çok parçaya bölünmüş. |
| (b) | Kontur sadeleştirme (DP, 4…12 köşe) bölgeyi kırpıyor | Mümkün: köşe > 12 iken tolerans ×1,3 büyür (`MaskOps.swift:284-308`) | "Kontur" düğmesi: çizgi sarı maskenin içine çekiliyorsa (b). Satırda `kontur/maske` oranı: ≈ 0,95+ normal, < 0,9 kırpma. Test: `testSimplificationDoesNotCropTheRegion` (L şekli 0,98). |
| (c) | Poligon/izdüşüm (ışın-düzlem, düzlem yüksekliği, ortanca, kırpma) | Kod: SAM köşeleri dokunuş yüksekliğinde (`CounterViewModel.swift:477`, `SamPipeline.swift:150`); finish ortanca düzleme izdüşürür | "Poligon" düğmesi: kesikli çizgi kontur ile aynı yerde mi? Kontur doğru, poligon kayık/küçük ise (c); teşhis `dokunuş` satırındaki kaynak `rememberedHeight/assumedHeight` ise yükseklik yanlış olabilir. |
| (d) | Oklüzyon taşı gizliyor | iPhone 11'de sahne oklüzyonu KAPALI (LiDAR yok, `ARSessionManager.swift:127`); people occlusion açık (yalnız insan) → iPhone 11 videosu için olası değil; 17 Pro Max'te olası | "Oklüzyon kapalı" (yalnız teşhis, kapanınca geri açılır): taşın eksik kısmı geri geliyorsa (d). |
| (e) | Kadraj dışı / görünmeyen bölge | **Doğrulandı (yapısal)**: SAM tek kareyle çalışır (`CounterViewModel.swift:451` `captureSamFrame`); kareden taşan tezgah, maskede görüntü kenarında biter → poligon o kenarda kesilir | Uzun tezgahın bir ucunu kadraja alıp seç, sonra diğer ucu: v5'te ikinci seçim birleşir (`samMultiRegion`), Poligon görünümünde tüm tezgah. |
| (f) | Manuel köşeler | Taş tam dokunulan köşelerde | Poligon görünümü köşeleri dokunulan yerlerde gösterir; videoda elle orta bölge çizildiyse (f). |

## 4. Bu turda yapılan en küçük geri alınabilir iyileştirmeler (her biri AppConfig bayrağı)

| Bayrak (vars.) | Ne | false/0 olunca |
|---|---|---|
| `samKeepsHoles` (true), `samHoleMinCells` 12, `samHoleMinAreaM2` 0,004 | SAM bölgesinin delikleri korunur, küçük gürültü atılır. **Lavabo/ocak TANINMAZ**: maskedeki her yeterli boşluk "delik"tir (UI metni de böyle der) | v4: delikler doldurulur |
| `samMultiRegion` (true) | Var olan çizime ikinci "Seç" seçimi düzlemde birleşim (5 mm ızgara, en büyük parça, delikler korunur); "Geri al" birleşimi tek adımda geri alır | v4: yeni seçim eskisinin yerine geçer |
| `cornerDragEnabled` (true) | Çizimde köşe işaretinin 44 pt yakınından sürükle → köşe taşınır (kesişme olursa taşınmaz) | Sürükleme yok |
| `excludeEnabled` (true) | "Hariç tut": elle delik (≥3 köşe, tezgah içinde, kesişmesiz) | Düğme yok |
| `useCatalogFinish` (true) | Katalog `finish` → roughness/clearcoat/specular | v4 değerleri |
| `textureExplicitMipmaps` (true) | Doku tam mip zinciriyle yüklenir | v4 `TextureResource.load(contentsOf:)` |
| `photoUsesHoles` (true) | Gerçekçi fotoğrafta delikler kamera görüntüsü kalır | v4 |
| Teşhis düğmeleri (Maske / Kontur / Poligon / Oklüzyon kapalı) | Sadece teşhis modunda; kapanınca hepsi sıfırlanır, oklüzyon geri açılır | — |

Fiyat/ölçü dış çokgenden (delikler alandan düşülmez: lavabo kesimi levhanın parçası; eşya deliği de ölçüyü değiştirmemeli).

## 5. Mimari karşılaştırma (karar: bu turda compositor YOK)

| | (A) RealityKit iyileştirme (bu tur) | (B) Kamera görüntüsü üzerinde Metal / depth-aware compositing (`ARView.renderCallbacks.postProcess`, iOS 15+) | (C) Tam özel Metal render |
|---|---|---|---|
| Uygulanabilirlik | Yüksek, mevcut yol | Orta: 2 geçiş (çeyrek çözünürlükte maskeli luminans + mip, tam ekran birleştirme) + Swift tarafı | Düşük: coaching, işaretler, ReplayKit, snapshot yeniden |
| iPhone 11 (A13, LiDAR yok) | Çalışıyor (v3/v4 cihazda koştu) | Muhtemel (çeyrek çözünürlük + mip ucuz) ama ölçülmedi; oklüzyon yalnız delikler | Muhtemel, çok iş |
| 17 Pro Max (LiDAR) | Çalışır; sahne oklüzyonu kaba (+8 mm) | Derinlik tamponuyla oklüzyon mümkün ama `sourceDepthTexture` içeriği (sahne mesh'i, people occlusion) doğrulanmadı | — |
| Gerçek gölge/yansıma | Yok (IBL ortalama) | Kamera luminansı aktarılabilir; **kusursuz olacağı garanti EDİLEMEZ** (eski desen/benek sızması, renkli eski tezgah, aşırı pozlama) | Aynı |
| Senkron riski | Yok (RealityKit) | Görünüm matrisi postProcess'te yok; `SceneEvents.Update`'te alınan `cameraTransform` ile aynı kare varsayımı doğrulanmadı → hızlı harekette kayma riski | Kendin yönetirsin |
| Doğrulanabilirlik (Windows) | Yüksek (TezgahCore testleri) | Düşük: Metal shader ve render-callback imzaları derlenmeden doğrulanamaz | Çok düşük |

**Karar:** Kanıt şu an kısmi kaplamanın büyük olasılıkla kapsam/seçim kaynaklı olduğunu gösteriyor ((e) yapısal
olarak doğrulandı, (a)/(b)/(c) teşhis görünümleriyle ayrılacak); ışık aktarımı compositor'ı bunu çözmez ve bu turda
güvenle (derleyicisiz, cihazsız) sığmaz. (B) tasarım olarak kalır: `AppConfig.surfaceRenderMode` deneysel bayrak
(varsayılan kapalı) ile, (1) teşhis görünümleri kapsamın düzeldiğini gösterdikten ve (2) cihazda `postProcess`
imzaları + `sourceDepthTexture` içeriği + hız ölçüldükten sonra. Riskler: siyah ekran (target'a kopya unutulursa),
sRGB/linear karışıklığı, görünüm matrisi gecikmesi, people occlusion'ın compositor sonrası kaybolması.

## 6. Cihazda karşılaştırma adımları (iPhone 11 ve 17 Pro Max)

Hazırlık: `bash tools/update.sh` → Run; teşhis modu (üst rozete 2 sn); ilk satır `sürüm <commit>` = bu commit.
Denetim Merkezi ekran kaydı açık. Her açı için: üstten ~45°, yandan alçak (~20°), uzaktan tüm tezgah.
Sahne: lavabolu bölge, ocaklı bölge, tezgah üstünde 2–3 eşya (kupa, şişe, kettle).

1. **Seçim (tek kare):** "Seç" → tezgahın ortasına dokun. "Maske" aç: sarı ham maske tezgahın neresini kapsıyor
   (kadraj dışı kısım yok — (e) beklenir). Satır: `maske hücre / bileşen / delik / kontur N nokta, kontur/maske`.
   Beklenen: oran ≥ 0,9; lavabo/ocak/eşyalar kırmızı delik (Kontur açık). Oran < 0,9 → (b), rapora yaz.
2. **Kontur vs poligon:** "Kontur" + "Poligon" aç. Telefonu oynatmadan: kesikli poligon kontur çizgisiyle çakışmalı
   ((c) yoksa). Sonra telefonu oynat: kontur/maske sabit (dondurulmuş kare, kayması normal), poligon tezgaha yapışık.
3. **Çoklu seçim:** tezgahın diğer ucunu kadraja al → "Seç" → dokun. Beklenen: "Seçim eklendi (N köşe)" ve poligon
   iki seçimin birleşimi; "Geri al" tek adımda önceki çizime döner. Ayrı parçalar → "Seçimler birbirine değmiyor" mesajı.
4. **Köşe düzeltme:** bir köşe işaretine basılı tutup sürükle → köşe parmağı izler; çizgiler kesişecekse taşınmaz.
5. **Hariç tut:** "Hariç tut" → lavabonun 4 köşesi → "Deliği kapat": kırmızı delik. Dışarı taşan delik → uyarı.
6. **Bitti:** taşta lavabo/ocak/eşya delikleri boş (gerçek görüntü). Ölçü/fiyat dış çokgen alanı (delik düşülmez).
   Satır `geometri: … (k mesh)`: mesh'e giren delik sayısı = çizilen delik sayısı olmalı.
7. **Oklüzyon A/B:** "Oklüzyon kapalı" aç/kapa. iPhone 11: fark yalnız el önündeyken (people occlusion). 17 Pro Max:
   kapalıyken kupalar taşın altında kalmalı; açıkken taşta delik/titreme varsa (+8 mm ofset) not et. Teşhis kapanınca
   oklüzyon otomatik geri açılır.
8. **Malzeme:** iki taş (calisco 1012 px ve çimstone 473 px) 30 cm ve 1 m'den: Console "Catalog" satırı
   `… px/mm, mipmaps=N` (N > 1 beklenir). Yakında çimstone belirgin bulanıksa G7 doğrulanır (çözüm: firma yüksek
   çözünürlüklü tarama, README "Katalog kalitesi").
9. **Gerçekçi fotoğraf:** delikler fotoğrafta da boş olmalı (Önce/Sonra kaydırıcı).

Geri dönüş: herhangi bir adım kötüleşirse ilgili bayrağı (bölüm 4) `false` yapıp tekrar derle ve rapora yaz.
