import AppKit

@main
enum IconGenerator {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
                let image = NSBitmapImageRep(cgImage: render(pixels: size * scale))
                try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
            }
        }
    }

    // Repeat one continuous corner four times around the center of the tile.
    static let tile: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -38, y: 110))
        for quadrant in 0..<4 {
            let turn = CGAffineTransform(rotationAngle: -CGFloat(quadrant) * .pi / 2)
            path.addLine(to: CGPoint(x: 38, y: 110), transform: turn)
            path.addCurve(to: CGPoint(x: 95, y: 95), control1: CGPoint(x: 67, y: 110),
                          control2: CGPoint(x: 82, y: 108), transform: turn)
            path.addCurve(to: CGPoint(x: 110, y: 38), control1: CGPoint(x: 108, y: 82),
                          control2: CGPoint(x: 110, y: 67), transform: turn)
        }
        path.closeSubpath()
        return path
    }()

    static func render(pixels: Int) -> CGImage {
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                bytesPerRow: 0, space: colorSpace,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(pixels) / 273.4
        context.translateBy(x: CGFloat(pixels) / 2, y: CGFloat(pixels) / 2)
        context.scaleBy(x: scale, y: scale)

        func gradient(_ tones: [CGFloat], stops: [CGFloat], border: Bool = false) {
            let colors = tones.map { CGColor(srgbRed: $0 / 255, green: $0 / 255, blue: ($0 + 1) / 255, alpha: 1) }
            let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: stops)!
            context.saveGState()
            context.addPath(tile)
            if border {
                context.setLineWidth(1.25)
                context.replacePathWithStrokedPath()
            }
            context.clip()
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 110), end: CGPoint(x: 0, y: -110),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }
        gradient([29, 16], stops: [0, 1])
        gradient([56, 34, 26], stops: [0, 0.4, 1], border: true)

        // Give the gap between the chevrons enough room at Finder's smallest sizes.
        let markScale: CGFloat = pixels <= 32 ? 1.5 : 1.19
        context.scaleBy(x: markScale, y: markScale)
        context.setFillColor(CGColor(srgbRed: 244.0 / 255, green: 244.0 / 255, blue: 243.0 / 255, alpha: 1))
        context.addPath(ForwardIcon.mark)
        context.fillPath()
        return context.makeImage()!
    }
}
