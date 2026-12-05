import Foundation
import SwiftUI
import UIKit
import CoreImage
import CatGameCore

/// Manages the local random 8-character `[0-9a-z]` visit code stored in `UserDefaults`
/// independently of `DiaryGameState` (survives `resetProgress()`, carries zero personal identity).
enum VisitIdentityStore {
    static let storageKey = "catlife.visitId.v1"

    static func loadOrCreate(
        userDefaults: UserDefaults,
        FallbackCache fallback: inout String?
    ) -> String {
        if let existing = userDefaults.string(forKey: storageKey),
           DiaryVisit.isValidVisitID(existing) {
            fallback = existing
            return existing
        }
        if let cached = fallback, DiaryVisit.isValidVisitID(cached) {
            userDefaults.set(cached, forKey: storageKey)
            return cached
        }
        var rng = SystemRandomNumberGenerator()
        let generated = DiaryVisit.generateVisitID(using: &rng)
        fallback = generated
        userDefaults.set(generated, forKey: storageKey)
        return generated
    }
}

/// Renders crisp, unblurred QR codes from serverless `https://wwwstationcat.org/visit?...` URLs.
enum VisitQRCodeRenderer {
    // CIContext is documented thread-safe by Apple; `nonisolated(unsafe)` satisfies Swift 6 strict
    // concurrency on Xcode 16.4 / iOS 18.5 SDK where CIContext is not yet annotated Sendable.
    private nonisolated(unsafe) static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func makeUIImage(for url: URL, scaleFactor: Int = 6) -> UIImage? {
        guard let data = url.absoluteString.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("L", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let factor = CGFloat(max(1, scaleFactor))
        let scaled = output.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    static func makeImage(for url: URL?) -> Image? {
        guard let url, let uiImage = makeUIImage(for: url) else { return nil }
        return Image(uiImage: uiImage)
    }
}
