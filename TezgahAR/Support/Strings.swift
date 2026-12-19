import Foundation
import TezgahCore

/// All Turkish UI text in one place. (The WhatsApp message phrases are in TezgahCore `QuoteMessage.Phrases`.)
enum Strings {
    enum Hint {
        static let moveSlowly = "Telefonu tezgahın üstünde yavaşça gezdir"
        static let tapFirstCorner = "Tezgahın bir köşesine dokun"
        static let tapNextCorner = "Sıradaki köşeye dokun"
        static let tapMoreOrFinish = "Tüm köşeleri işaretleyince “Bitti”ye bas"
        static let pickStone = "Alttan taş seç, ölçü ve fiyat hazır"
        static let surfaceNotFound = "Yüzey bulunamadı. Telefonu biraz gezdirip tekrar dokun."
        /// Coaching done and ARKit classified a plane as table.
        static let counterFound = "Tezgah bulundu, köşelerine dokun"
        /// No countertop-height surface for a while, or two taps in a row found nothing.
        static let whiteSurfaceTip = "Beyaz veya parlak tezgahlarda üzerine bir kitap, havlu ya da gazete koyup telefonu yavaşça gezdir."
        /// Once after coaching (AR uses the normal wide camera; there is no 0.5x in AR).
        static let stepBack = "Tezgahın tamamını görmek için bir adım geri çekil"
        /// v5 "Hariç tut": a hole drawn by hand.
        static let excluding = "Taş olmayacak alanın (lavabo, ocak) köşelerine dokun, sonra “Deliği kapat”"
        static let excludeNeedsOutline = "Önce tezgahın köşelerini işaretle"
        static let holeInvalid = "Delik tezgahın içinde olmalı ve çizgileri kesişmemeli"

        /// Tap rejected by the surface filter (shown briefly).
        static func wrongSurface(_ rejection: SurfaceRejection) -> String {
            switch rejection {
            case .classified(let surface):
                switch surface {
                case .floor: return "Bu zemin gibi görünüyor, tezgahın üstüne dokun"
                case .ceiling: return "Bu tavan gibi görünüyor, tezgahın üstüne dokun"
                case .seat: return "Bu oturma yeri gibi görünüyor, tezgahın üstüne dokun"
                case .wall: return "Bu duvar gibi görünüyor, tezgahın üstüne dokun"
                case .window: return "Bu pencere gibi görünüyor, tezgahın üstüne dokun"
                case .door: return "Bu kapı gibi görünüyor, tezgahın üstüne dokun"
                case .table, .unknown: return "Burası tezgah gibi görünmüyor, tezgahın üstüne dokun"
                }
            case .height(let meters) where meters < 0.3:
                // Barely above (or below) the floor: it is the floor.
                return wrongSurface(.classified(.floor))
            case .height(let meters):
                return "Bu yüzey zeminden " + TurkishFormat.meters(Double(meters))
                    + " yüksekte, tezgah gibi görünmüyor. Tezgahın üstüne dokun."
            case .cameraDrop(let meters) where meters > AppConfig.counterBelowCameraMax:
                // Floor not known yet, but the point is far below the phone: most likely the floor.
                return wrongSurface(.classified(.floor))
            case .cameraDrop:
                return wrongSurface(.classified(.unknown))
            }
        }
    }

    /// One-tap countertop selection (v3).
    enum Sam {
        static let tapOnce = "Tezgahın üstüne bir kez dokun"
        static let detecting = "Tezgah algılanıyor…"
        static let failed = "Algılanamadı, köşeleri elle işaretle"
        static let cornersReady = "Köşeler hazır. Gerekirse köşeyi sürükleyerek düzelt, sonra “Bitti”ye bas."
        /// v5: a further selection was merged with the outline.
        static func merged(corners: Int) -> String {
            "Seçim eklendi (\(corners) köşe). Görünmeyen kısım için telefonu kaydırıp tekrar “Seç”."
        }
        /// v5: the selections do not touch; only the biggest piece is used.
        static let separatePieces = "Seçimler birbirine değmiyor; en büyük parça kullanıldı."
        /// v5: holes kept. Honest: gaps in the mask, not a recognized sink / cooktop.
        static func holesKept(_ count: Int) -> String {
            "\(count) boşluk taş dışında bırakıldı (lavabo, ocak ya da eşya olabilir). Yanlışsa “Sıfırla”."
        }
    }

    enum Button {
        static let oneTap = "Tek dokunuşla seç"
        static let cancel = "Vazgeç"
        static let undo = "Geri al"
        static let reset = "Sıfırla"
        static let done = "Bitti"
        static let photo = "Fotoğraf"
        static let save = "Kaydet"
        static let share = "Paylaş"
        static let close = "Kapat"
        static let expand = "Paneli aç"
        static let collapse = "Paneli küçült"
        static let oneTapShort = "Seç"
        static let video = "Video"
        static let stop = "Durdur"
        static let whatsapp = "WhatsApp'tan Teklif Al"
        static let openSettings = "Ayarları Aç"
        static let retry = "Tekrar dene"
        static let exclude = "Hariç tut"
        static let excludeDone = "Deliği kapat"
    }

    enum Quote {
        static let area = "Alan"
        static let estimatedPrice = "Tahmini fiyat"
        static let approximate = "yaklaşık"
        static let approximateNote = "Bu cihazda LiDAR yok; ölçüler yaklaşıktır."
        static let edges = "Kenarlar"
        static func unitPrice(_ formatted: String) -> String { "Birim: " + formatted }
    }

    enum Capture {
        static let photoSaved = "Fotoğraf Fotoğraflar'a kaydedildi"
        static let videoSaved = "Video Fotoğraflar'a kaydedildi"
        static let photoFailed = "Fotoğraf alınamadı"
        static let saveFailed = "Fotoğraflar'a kaydedilemedi"
        static let recordingUnavailable = "Ekran kaydı bu cihazda kullanılamıyor"
        static let recordingFailed = "Video kaydı başlatılamadı"
        static let recordingStopFailed = "Video kaydı kaydedilemedi"
        static let recording = "Kaydediliyor"
        static let preparingPhoto = "Gerçekçi fotoğraf hazırlanıyor…"
        static let before = "Önce"
        static let after = "Sonra"
        static let realisticTitle = "Gerçekçi fotoğraf"
        static let shareHint = "Paylaş menüsünden WhatsApp'ı seçebilirsin"

        /// The realistic photo could not be made; the screen photo (snapshot) was used instead.
        static func realisticFallback(_ error: PhotoPlanError?) -> String {
            switch error {
            case .behindCamera?:
                return "Gerçekçi fotoğraf için bir adım geri çekil. Ekran fotoğrafı kaydedildi."
            case .outOfView?:
                return "Gerçekçi fotoğraf için tezgahı kadraja al. Ekran fotoğrafı kaydedildi."
            case .degenerate?, nil:
                return "Gerçekçi fotoğraf oluşturulamadı. Ekran fotoğrafı kaydedildi."
            }
        }
    }

    enum Permission {
        static let cameraTitle = "Kamera izni gerekli"
        static let cameraBody = "Tezgahını görebilmemiz için kamera izni gerekiyor. Ayarlar'dan kamera iznini açabilirsin."
        static let photosDenied = "Fotoğraflar'a kaydetme izni yok. Ayarlar'dan izin verebilirsin; şimdilik paylaş menüsünü kullanabilirsin."
    }

    enum Unsupported {
        static let title = "Bu cihaz AR desteklemiyor"
        static let body = "Tezgah görselleştirme için artırılmış gerçeklik (ARKit) destekleyen bir iPhone gerekir. Lütfen daha yeni bir iPhone ile dene."
    }

    enum Errors {
        static let configTitle = "Uygulama ayarları okunamadı"
        static let brandConfig = "Firma ayarları (BrandConfig.json) okunamadı veya hatalı."
        static let catalog = "Taş kataloğu (catalog.json) okunamadı veya boş."
        static let meshFailed = "Tezgah yüzeyi oluşturulamadı. Sıfırlayıp tekrar dene."
        static let textureFailed = "Taş dokusu yüklenemedi"
        static let whatsappNotConfigured = "WhatsApp numarası ayarlanmamış (BrandConfig.json → whatsapp_number)."

        static func polygon(_ error: PolygonError) -> String {
            switch error {
            case .tooFewPoints:
                return "En az 3 köşe gerekli."
            case .degenerate:
                return "Köşeler bir alan oluşturmuyor. Noktaları tezgahın köşelerine koy."
            case .selfIntersecting:
                return "Çizgiler kesişiyor. Son noktayı geri al ve köşeleri sırayla işaretle."
            case .triangulationFailed:
                return "Yüzey oluşturulamadı. Sıfırlayıp tekrar dene."
            }
        }
    }

    /// Hidden diagnostics mode (long press on the top bar). Technical text, read from screen recordings.
    enum Diagnostics {
        static let enabled = "Teşhis modu açık"
        static let build = "sürüm"
        static let camera = "kamera"
        static let belowCamera = "kamera altı"
        static let abovePlanes = "kamera üstü/tavan yok sayıldı"
        static let floorClassified = "floor sınıfı"
        static let floorBigLowPlane = "büyük alçak plane"
        static let floorNoCandidates = "yok: aday plane yok"
        static let floorNotFarBelow = "yok: en derin plane"
        static let floorTooSmall = "yok: alçak plane küçük"
        static let disabled = "Teşhis modu kapalı"
        static let yes = "var"
        static let no = "yok"
        static let planeClassification = "plane sınıf"
        static let meshClassification = "mesh sınıf"
        static let tracking = "takip"
        static let horizontalPlanes = "yatay plane"
        static let floor = "zemin"
        static let counter = "tezgah"
        static let tap = "dokunuş"
        static let accepted = "KABUL"
        static let rejected = "RED"
        static let notFound = "BULUNAMADI"
        static let tooFar = "çok uzak"
        static let rayMissed = "ışın kesmedi"
        static let heightUnknown = "yükseklik bilinmiyor"
        static let score = "skor"
        static let corners = "köşe"
        static let failed = "hata"
        // v5 coverage diagnostics.
        static let geometry = "geometri"
        static let maskCells = "maske hücre"
        static let components = "bileşen"
        static let holes = "delik"
        static let contour = "kontur"
        static let points = "nokta"
        static let coverage = "kontur/maske"
        static let pieces = "parça"
        static let union = "birleşim"
        static let toggleMask = "Maske"
        static let toggleContour = "Kontur"
        static let togglePolygon = "Poligon"
        static let toggleOcclusion = "Oklüzyon kapalı"
        static let frozenFrameNote = "Maske/kontur: son seçimin karesi (kamera oynayınca kayar)"
    }

    enum Accessibility {
        static func edgeLabel(_ index: Int, _ length: String) -> String { "Kenar \(index + 1): \(length)" }
        static let logo = "Firma logosu"
    }
}
