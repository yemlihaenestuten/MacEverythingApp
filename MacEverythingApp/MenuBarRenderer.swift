import AppKit

enum MenuBarRenderer {
    /// Küçük simge + çok satırlı metin. Şablon (template) görüntü olduğu için menü çubuğu rengine uyar.
    static func image(lines: [String]) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let strings = lines.map { NSAttributedString(string: $0, attributes: attrs) }

        let iconSize: CGFloat = 9
        let gap: CGFloat = 4
        let lineHeight: CGFloat = 10
        let textW = ceil(strings.map { $0.size().width }.max() ?? 0)
        let contentHeight = CGFloat(strings.count) * lineHeight
        let height = max(22, contentHeight + 2)
        let size = NSSize(width: iconSize + gap + textW + 2, height: height)

        let config = NSImage.SymbolConfiguration(pointSize: iconSize, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.black]))
        let icon = NSImage(systemSymbolName: "bolt.circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)

        let image = NSImage(size: size, flipped: false) { rect in
            var y = (rect.height - contentHeight) / 2 + contentHeight - lineHeight + 1
            for s in strings {
                s.draw(at: NSPoint(x: iconSize + gap, y: y))
                y -= lineHeight
            }
            icon?.draw(in: NSRect(x: 0, y: (rect.height - iconSize) / 2, width: iconSize, height: iconSize))
            return true
        }
        image.isTemplate = true
        return image
    }
}
