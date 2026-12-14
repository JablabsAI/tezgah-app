import SwiftUI
import UIKit
import TezgahCore

/// Loaded white-label brand: config + derived colors + logo.
struct BrandTheme {
    let config: BrandConfig
    let accent: Color
    let accentUIColor: UIColor
    let logo: UIImage?
}

enum BrandLoader {
    enum LoadError: Error {
        case missingFile(String)
        case invalidColor(String)
    }

    /// Reads `Brand/BrandConfig.json` (+ logo) from the app bundle.
    static func load(bundle: Bundle = .main) throws -> BrandTheme {
        guard let url = bundle.url(
            forResource: AppConfig.brandConfigName,
            withExtension: "json",
            subdirectory: AppConfig.brandFolder
        ) else {
            throw LoadError.missingFile(AppConfig.brandFolder + "/" + AppConfig.brandConfigName + ".json")
        }
        let config = try BrandConfig.decode(from: Data(contentsOf: url))
        guard let rgba = HexColor.parse(config.primaryColor) else {
            throw LoadError.invalidColor(config.primaryColor)
        }
        #if DEBUG
        if !config.validationIssues.isEmpty {
            print("[Brand] BrandConfig.json issues: \(config.validationIssues)")
        }
        #endif
        let uiColor = UIColor(
            red: CGFloat(rgba.red),
            green: CGFloat(rgba.green),
            blue: CGFloat(rgba.blue),
            alpha: CGFloat(rgba.alpha)
        )
        return BrandTheme(
            config: config,
            accent: Color(uiColor: uiColor),
            accentUIColor: uiColor,
            logo: loadLogo(named: config.logo, bundle: bundle)
        )
    }

    private static func loadLogo(named fileName: String, bundle: Bundle) -> UIImage? {
        let name = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        guard !name.isEmpty, let url = bundle.url(
            forResource: name,
            withExtension: ext.isEmpty ? "png" : ext,
            subdirectory: AppConfig.brandFolder
        ) else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }
}
