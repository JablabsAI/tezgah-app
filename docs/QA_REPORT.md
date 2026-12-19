# QA raporu — 2026-12-19 (commit 86b2887)

QA ekibi: qa-derleyici, qa-proje, qa-ar, qa-mantik (sadece bulur). Birleştiren: ana oturum. Düzelten: ios-ajani.
Bağlam: Cihaz testi 1 (iPhone 13, LiDAR yok, 3bcc352) beyaz tezgahta her dokunuşta "Yüzey bulunamadı". 023b52d zinciri ekledi.
Kullanıcı tekrar "bulunamadı" bildirdi; qa-ar hükmü: 86b2887 bu metni art arda iki kez gösteremez → cihazda büyük olasılıkla
eski derleme (git pull sonrası `xcodegen` çalıştırılmamış; QA-P1). Swift derleme hatası bulunmadı (qa-derleyici, qa-mantik).
77 TezgahCore testinin beklenen değerleri Python aynasıyla doğrulandı; kırmızı beklenmiyor.

## Düzeltilecekler (öncelik sırası)

### QA-1 MAJOR — Zemin bilinmezken köşe zemine konuyor ve "tezgah yüksekliği" olarak hatırlanıyor (3 ajan bağımsız buldu)
Yer: `ARSessionManager.swift:288-300, 349-351`, `SurfaceFilter.swift:174-178`, `CounterHeight.swift:22, 122-127, 140-143`.
`floorY == nil` iken sınıfsız `infinitePlane` (ve LiDAR'sız `estimatedPlane`) isabeti `.accepted(.unverified)` → köşe zeminde,
`rememberedCounterY` = zemin y. Alan/fiyat ≈ (H/(H−0,9))² kat (H=1,4 m → ~7,8x), WhatsApp teklifine gider. Ayrıca
`isCounterSurfaceKnown` zemin plane'ini tezgah sayıyor → kitap ipucu çıkmıyor.
Düzeltme: kamera-göreli tezgah bandı — zemin bilinmezken bir isabet yalnızca kameranın `AppConfig.counterBelowCameraMin..Max`
(0,15–0,90 m) altındaysa kabul; `.unverified` isabetler `rememberedCounterY`'ye yazılmaz ve "yaklaşık" sayılır;
`isCounterSurfaceKnown` aynı bandı kullanır. `decide`/`filterSettings`'e `cameraY` geçir. Testler: floorY nil senaryoları.

**Durum: düzeltildi** (TezgahCore `SurfaceFilter.swift`: `SurfaceFilterSettings.counterBelowCameraMin/Max` + `isInCameraBand`, `decide(…, cameraY:)` zemin bilinmezken bant dışını `.rejected(.cameraDrop)` yapar, yeni kabul `.cameraBand`; `CounterHeight.swift`: `HitQuality` (`.unverified` hatırlanmaz ve "yaklaşık"), `isCounterSurfaceKnown(…, cameraY:)` aynı bandı kullanır; `ARSessionManager.swift`: `SurfaceContext` ile `cameraY` her karara geçer, `finishTap` sadece doğrulanmış + ölçülmüş isabeti hatırlar; `CounterViewModel.swift`: köşe kalitesi `pointQualities`; `AppConfig.swift` 0,15 / 0,90. Testler: `testWhiteCounterOverUnknownFloorLandsAtCounterHeight` (7,84x senaryosu), `testCounterSurfaceKnownUsesTheCameraBand`, `testHitQuality`, `testCameraBandWhileFloorUnknown`.)

### QA-2 MAJOR — `.table` sınıflı başka masa (yemek masası 0,75 m / sehpa 0,45 m) yükseklik kontrolsüz tezgah sayılıyor
Yer: `SurfaceFilter.swift:164-167`, `CounterHeight.swift:51-54` (`planeCandidateY`).
Düzeltme: zemin biliniyorsa `.table` için de 0,80–1,00 m aralığı (infinitePlane kaynağında ve planeCandidateY'de); zemin
bilinmiyorsa QA-1 kamera bandı. Testler.

**Durum: düzeltildi** (`SurfaceFilterSettings.heightCheckTables`; `CounterHeight.filterSettings(.infinitePlane)` açar → `.table` da 0,80–1,00 m, zemin yoksa kamera bandı; `planeCandidateY` zemin biliniyorsa sadece aralıktaki plane'ler (masa öncelikli), zemin yoksa bant; "Tezgah bulundu" ipucu da aynı kuralla (`ARSessionManager.refreshSurfaceState`). Plane sınırı içindeki `.table` dokunuşu ürün kuralı gereği kabul (kullanıcı o yüzeye dokundu). Testler: `testDiningAndCoffeeTablesAreNotTheCountertop`, `testTableExtendedUnderTheCounterIsHeightChecked`.)

### QA-3 MAJOR — Zemin bilinmezken uzak tezgah noktası "çok uzak" diye sessizce atlanıp `.notFound`
Yer: `ARSessionManager.swift:288-291` (4 m sınırında `continue`, ret kaydı yok), `CounterHeight.fallbackPlane` nil.
Düzeltme: zemin yokken son yedek — kameranın ≥0,6 m altındaki en alçak yatay plane'i (alan şartı olmadan) zemin adayı say;
o da yoksa kamera y − `AppConfig.assumedCameraAboveCounter` (0,45 m) "yaklaşık" tezgah yüksekliği. Teşhis satırı floorY'nin
neden nil olduğunu göstersin. Aşağı bakan/kameranın üstündeki plane'ler (üst dolap altı, tavan) `hasHorizontalPlane`'e sayılmasın.

**Durum: düzeltildi** (`CounterHeight.fallbackPlane(…, cameraY:, floorCandidateMinDrop:, assumedCameraAboveCounter:)`: zemin yokken bant içindeki plane → `floorCandidateY` (kameranın ≥0,6 m altındaki en alçak sınıfsız plane, alan şartsız; +0,90 bantta kalmalı) → kamera y − 0,45 (yeni kaynak `HitSource.cameraHeight`, "yaklaşık"); `SurfaceFilter.floorEvidence` + `FloorMissingReason` teşhiste zeminin neden bilinmediğini yazar; `SurfaceFilter.planesBelowCamera` kameranın 0,10 m altından yukarıdaki ve `.ceiling` plane'leri `hasHorizontalPlane` / zemin / aday hesabından çıkarır (teşhiste "+N kamera üstü"); "çok uzak" adımı teşhiste y ile yazılır. Testler: `testFloorCandidateMustGiveAPlausibleCounter`, `testCameraHeightFallbackWithoutAnyPlane`, `testFloorUnknownBandPlaneIsTheCountertopCandidate`, `testFloorEvidenceExplainsAMissingFloor`, `testPlanesAboveTheCameraAreIgnored`.)

### QA-P1 BLOCKER (süreç) — `git pull` sonrası `xcodegen` çalıştırılmazsa yeni dosyalar (Diagnostics.swift) derlemeye girmez
Düzeltme: README'de büyük uyarı "her git pull sonrası: xcodegen → Build"; `tools/update.sh` (git pull + fetch_models + xcodegen).
Uygulamada sürüm göstergesi: teşhis metninin ilk satırı = git kısa commit (derlemede Info.plist'e yazılan `TezgahGitCommit`,
project.yml preBuildScript ile; yoksa "?") — cihazdaki sürüm videodan okunabilsin. TODO(mac).

**Durum: düzeltildi** (README "Mac'te derleme" başında büyük uyarı, ana yol `bash tools/update.sh`; yeni `tools/update.sh` (git pull --ff-only → fetch_models → xcodegen; bash 3.2, `set -euo pipefail`); `project.yml` `postBuildScripts` "Git commit -> Info.plist" (PlistBuddy Set/Add, input `$(TARGET_BUILD_DIR)/$(INFOPLIST_PATH)`, `basedOnDependencyAnalysis: false`, her durumda `exit 0`, kirli ağaçta sonunda `+`), `info.properties` `TezgahGitCommit: "?"`, `ENABLE_USER_SCRIPT_SANDBOXING: NO`; `Diagnostics.swift` `BuildInfo` → teşhis metninin ilk satırı `sürüm <commit> | <sürüm> (<build>)`. TODO(mac) `project.yml:74`.)

### QA-P2 BLOCKER (koşullu) — Modeller indirilmeden derleme "Build input file cannot be found: …mlpackage"
Yer: `project.yml:51-62` (`type: file` + `optional: true` dosyayı yine Compile Sources'a ekler).
Düzeltme: README'de modeli zorunlu adım yap, "modelsiz çalışır" iddiasını kaldır (kod yine modelsiz çalışabilir, ama proje
modelsiz derlenmez). (Alternatif `type: group` yaklaşımı Mac'te doğrulanmadan uygulanmasın.)

**Durum: düzeltildi** (README: modeller zorunlu, "modelsiz çalışır" iddiası kaldırıldı; `project.yml` ve `tools/fetch_models.sh` yorumları düzeltildi; `type: group` alternatifi uygulanmadı; `docs/TODO_MAC.md` ilgili madde güncellendi.)

### QA-P3 MINOR — Her `xcodegen` Xcode'da seçilen Team'i siler
Düzeltme: `Config/Brand.xcconfig` sonuna `#include? "Local.xcconfig"`; `Config/Local.xcconfig.example` (`DEVELOPMENT_TEAM = XXXXXXXXXX`);
`.gitignore`'a `Config/Local.xcconfig`; README'de Team ID'nin nereden bulunacağı.

**Durum: düzeltildi** (`Config/Brand.xcconfig` son satırı `#include? "Local.xcconfig"`; yeni `Config/Local.xcconfig.example`; `.gitignore` `Config/Local.xcconfig`; README 2. adım: Team ID'nin yeri; `tools/update.sh` dosya yoksa hatırlatır; `tools/static_check.py` kontrol eder.)

### QA-P4 MINOR — fetch_models.sh `resolve/main` + sadece model.mlmodel hash'i
Düzeltme: Hugging Face commit'ine sabitle (commit sha'yı `https://huggingface.co/api/models/apple/coreml-sam2.1-tiny` revizyonundan
Mac'te alınacak — bilinmiyorsa `main` kalsın ve TODO(mac)); weight.bin için de sha256 (Windows'ta bilinmiyor → TODO(mac),
script "hash yoksa sadece uyar" davransın).

**Durum: düzeltildi, değerler Mac'te girilecek** (`tools/fetch_models.sh`: `REVISION="${SAM_REVISION:-main}"` + commit sha'sını alma komutu, TODO(mac) `:19`; `expected_weight_sha` + `weight_ok`: hash boşsa sadece uyarır ve hesaplanan değeri yazar, doluysa doğrular, TODO(mac) `:37`. İndirme yasak olduğu için sha'lar Windows'ta bilinmiyor.)

### QA-4 MINOR — Kitap/havlu ipucu bir kez çıkınca kalıcı
Yer: `CounterViewModel.swift:522-524, 169`. Düzeltme: tezgah yüzeyi bilinince `showsSurfaceTip` ve ıska sayacı sıfırlansın.

**Durum: düzeltildi** (`CounterViewModel.swift`: `updateSurfaceTip` tezgah yüzeyi bilinince `showsSurfaceTip = false` + `consecutiveMisses = 0`; kabul edilen dokunuşta da ipucu kapanır.)

### QA-5 MINOR — Sadece infinitePlane reddi varken (zemin) kullanıcı "zemin gibi görünüyor" görüyor
Yer: `ARSessionManager.swift:338-339`. Düzeltme: ret yalnızca infinitePlane adımından geliyorsa `.notFound` (kitap ipucu yolu).

**Durum: düzeltildi** (`CounterHeight.reportsRejection(source:)`: sadece `.plane` / `.estimated` reddi kullanıcıya gösterilir; `ARSessionManager.resolveTap`: sadece infinitePlane reddi varsa `.notFound` (kitap ipucu yolu). Test: `testRejectionReporting`.)

### QA-6 MINOR — "Bulunamadı"da titreşim yok; aynı toast metni tekrar atanınca süre yenilenmiyor
Yer: `CounterViewModel.swift:165-173`, `ARScreen.swift:164`. Düzeltme: uyarı titreşimi + sayaçlı toast kimliği.

**Durum: düzeltildi** (`CounterViewModel.swift`: `.notFound`'da uyarı titreşimi; `toastID` her atamada artar, `dismissToastAfterDelay` kimliğe bakar; `ARScreen.swift` `.task(id: viewModel.toastID)`.)

### QA-7 MINOR — Zemin olarak kullanılan sınıfsız plane'e dokunuş köşe kabul ediliyor
Yer: `SurfaceFilter.swift:111, 174-176`. Düzeltme: floorY biliniyorsa ve |pointY − floorY| < minHeight/2 → sınıfsızda da ret.

**Durum: düzeltildi** (`SurfaceFilter.decide`: zemin biliniyorsa sınıfsız plane |h| < minHeight/2 → `.rejected(.height)`; aralıktaysa artık `.heightInRange` (doğrulanmış, hatırlanabilir). Test: `testUnclassifiedPlaneAtTheFloorIsRejected`; `testInfinitePlaneIsHeightChecked` beklentisi güncellendi.)

### QA-8 MINOR — Papyon çizimde yanlış hata mesajı
Yer: `PolygonBuilder.swift:239-240`. Düzeltme: `isSelfIntersecting` alan kontrolünden önce.

**Durum: düzeltildi** (`PolygonBuilder.validated`: alan < min iken yelpaze alanı (`fanArea`) > min ve kendini kesiyorsa `.selfIntersecting`; tek doğrudaki köşeler `.degenerate` kalır — kesişim kontrolünü düz öne almak üst üste binen kenarlar yüzünden bu durumu da "kesişiyor" yapardı. Test: `testSymmetricBowTieReportsCrossingNotDegenerate`.)

### QA-9 MINOR — Katalogda tek bozuk ürün tüm kataloğu düşürüyor (white-label sağlamlığı)
Yer: `CatalogItem.swift:88`. Düzeltme: `code` Int de kabul; `price_per_m2` String sayı da kabul; bozuk ürün atlanıp loglansın
(en az 1 geçerli ürün yoksa hata ekranı).

**Durum: düzeltildi** (`CatalogItem.swift`: `code` sayı kabul, `price_per_m2` / `texture_size_cm` sayısal metin kabul ("9100", "9100,5"); `Catalog` kayıplı çözümleme: bozuk ürün ve tekrarlanan id atlanır, `Catalog.decodeReport` → `SkippedCatalogItem`; `CatalogStore.swift` atlananları Logger (kategori "Catalog") ile yazar; 0 geçerli ürün → mevcut hata ekranı. Testler: `testCatalogItemMissingTextureIsSkipped`, `testCatalogLenientValueTypes`, `testCatalogSkipsBrokenItemsAndKeepsTheRest`, `testCatalogRootMustBeValid`.)

### QA-10 NOT — Teşhis videoları iOS Denetim Merkezi ekran kaydıyla çekilmeli (uygulamanın Video kaydı kontrolleri gizler).
README test bölümüne eklenecek.

**Durum: düzeltildi** (README "Testler > Cihaz testi videoları": Denetim Merkezi ekran kaydı + teşhis modu açık.)

## Sorunsuz bulunanlar (özet)
Yeni API'ler (existingPlaneInfinite, ray(through:), DebugOptions) iOS 13+ geçerli; dokunma koordinatları ve coaching overlay
sorunsuz; SAM zinciri ve iptal; Info.plist, asset catalog (ikon 1024 RGB alfasız), klasör referansları, Package.swift, test
hedefi (`@testable` yok, sadece public API); QuoteMessage encoding, TurkishFormat, MaskOps/DP/afin/kamera ışını işaretleri;
iPhone 13 oturum konfigürasyonu geçerli.
