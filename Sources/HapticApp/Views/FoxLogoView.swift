import AppKit
import SwiftUI

/// Loads VIXI's official cropped, transparent Fox logo directly from bundled resources
/// (supports both packaged `VIXI.app` via `Bundle.main` and `swift run` via `Bundle.module`).
enum VixiLogoAssets {
    static let colorImage: NSImage? = loadImage(named: "VixiLogo")
    static let templateImage: NSImage? = loadImage(named: "VixiLogoTemplate")

    private static func loadImage(named name: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        if let url = Bundle.module.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return nil
    }

    /// Creates a crisp, Retina-ready macOS menu bar template icon directly from the supplied fox artwork.
    static func makeMenuBarTemplateIcon(isSpeaking: Bool) -> NSImage {
        let iconHeight: CGFloat = 17
        let foxWidth: CGFloat = 15.5
        let totalWidth: CGFloat = isSpeaking ? 22 : 17

        let image = NSImage(size: NSSize(width: totalWidth, height: iconHeight), flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.interpolationQuality = .high

            if let src = templateImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let aspect = CGFloat(src.width) / CGFloat(max(1, src.height))
                let drawH = iconHeight - 1.5
                let drawW = min(foxWidth, drawH * aspect)
                let rect = CGRect(
                    x: (isSpeaking ? 0.5 : (totalWidth - drawW) / 2.0),
                    y: (iconHeight - drawH) / 2.0,
                    width: drawW,
                    height: drawH
                )
                cg.draw(src, in: rect)
            }

            if isSpeaking {
                cg.setFillColor(NSColor.black.cgColor)
                cg.fillEllipse(in: CGRect(x: totalWidth - 4.0, y: (iconHeight - 3.5) / 2.0, width: 3.5, height: 3.5))
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// Renders the official supplied VIXI fox logo with exact proportions, Retina sharpness,
/// and subtle optional pulse while the trackpad motor is speaking.
struct VixiLogoView: View {
    var height: CGFloat = 20
    var pulsingLevel: Float = 0
    var isActive: Bool = false
    var reduceMotion: Bool = false

    var body: some View {
        Group {
            if let img = VixiLogoAssets.colorImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .aspectRatio(contentMode: .fit)
                    .frame(height: height)
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: height * 0.75, weight: .semibold))
            }
        }
        .scaleEffect(isActive && !reduceMotion ? (1.0 + CGFloat(pulsingLevel) * 0.08) : 1.0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pulsingLevel)
        .accessibilityLabel("VIXI")
    }
}
