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
    }

    enum Button {
        static let undo = "Geri al"
        static let reset = "Sıfırla"
        static let done = "Bitti"
        static let photo = "Fotoğraf"
        static let video = "Video"
        static let stop = "Durdur"
        static let whatsapp = "WhatsApp'tan Teklif Al"
        static let openSettings = "Ayarları Aç"
        static let retry = "Tekrar dene"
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

    enum Accessibility {
        static func edgeLabel(_ index: Int, _ length: String) -> String { "Kenar \(index + 1): \(length)" }
        static let logo = "Firma logosu"
    }
}
