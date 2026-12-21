import AppKit

enum ForwardIcon {
    // Both icons use the same pair of stepped chevrons, centered on the origin.
    static let mark: CGPath = {
        let corners: [CGPoint] = [
            .init(x: 0, y: 0), .init(x: 22, y: 0), .init(x: 22, y: 18), .init(x: 39, y: 18),
            .init(x: 39, y: 40), .init(x: 22, y: 40), .init(x: 22, y: 58), .init(x: 0, y: 58),
            .init(x: 0, y: 36), .init(x: 17, y: 36), .init(x: 17, y: 22), .init(x: 0, y: 22),
        ]
        let chevron = CGMutablePath()
        chevron.move(to: CGPoint(x: 0, y: 11))
        for (i, corner) in corners.enumerated() {
            func inset(toward point: CGPoint) -> CGPoint {
                let dx = point.x - corner.x, dy = point.y - corner.y
                let scale = 4.5 / hypot(dx, dy)
                return CGPoint(x: corner.x + scale * dx, y: corner.y + scale * dy)
            }
            chevron.addLine(to: inset(toward: corners[(i + corners.count - 1) % corners.count]))
            chevron.addQuadCurve(to: inset(toward: corners[(i + 1) % corners.count]), control: corner)
        }
        chevron.closeSubpath()

        let pair = CGMutablePath()
        pair.addPath(chevron, transform: CGAffineTransform(translationX: -43.5, y: -29))
        pair.addPath(chevron, transform: CGAffineTransform(translationX: 4.5, y: -29))
        return pair
    }()

    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: rect.midX, y: rect.midY)
            context.scaleBy(x: rect.width / 96, y: rect.height / 96)
            context.setFillColor(NSColor.black.cgColor)
            context.addPath(mark)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
