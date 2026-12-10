import SwiftUI
import AppKit

/// Bundled provider glyphs, shared by the live cards and image exports.
struct ProviderLogo: View {
    enum Provider: String, CaseIterable { case codex, claude, antigravity, gemini }
    let provider: Provider
    var size: CGFloat = 18

    private static let images: [Provider: NSImage] = Dictionary(uniqueKeysWithValues: Provider.allCases.map { provider in
        let url = Bundle.main.url(forResource: provider.rawValue, withExtension: "pdf", subdirectory: "BrandIcons")
            ?? Bundle.module.url(forResource: provider.rawValue, withExtension: "pdf", subdirectory: "BrandIcons")
        let image = url.flatMap { NSImage(contentsOf: $0) } ?? NSImage()
        image.isTemplate = true
        return (provider, image)
    })

    private var tint: Color {
        switch provider {
        case .codex: .primary
        case .claude: Color(red: 0.85, green: 0.47, blue: 0.34)
        case .antigravity: Color(red: 0.26, green: 0.52, blue: 0.96)
        case .gemini: Color(red: 0.55, green: 0.42, blue: 0.96)
        }
    }

    var body: some View {
        Image(nsImage: Self.images[provider]!)
            .resizable()
            .renderingMode(.template)
            .scaledToFit()
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
