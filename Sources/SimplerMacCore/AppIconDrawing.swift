import CoreGraphics
import Foundation

/// Draws the app icon's artwork: white marks on a clear background, one image per layer of
/// the Icon Composer file. `scripts/render-icon.sh` turns them into `Resources/AppIcon.icon`,
/// and the system adds the background, the rounded shape, and the glass.
///
/// There are two designs, for choosing. `shipped` is the one in the app.
public enum AppIconDrawing {
    /// The side of the square canvas, in pixels. Icon Composer's canvas for a Mac icon.
    public static let canvas: CGFloat = 1024

    /// The design in `Resources/AppIcon.icon`. To ship another, change this one line and run
    /// `scripts/render-icon.sh`.
    public static let shipped = Design.toggleSwitch

    public enum Design: Int, CaseIterable, Sendable {
        /// One big switch, turned on: the app is a set of switches that make the Mac simpler.
        case toggleSwitch = 1
        /// A window with four arrows pointing in from its corners: kept from filling the screen.
        case windowKeptIn = 2

        public var title: String {
            switch self {
            case .toggleSwitch: "Switch"
            case .windowKeptIn: "Window kept in"
            }
        }

        /// The background gradient, top color first, as sRGB components: a calm green.
        public var gradient: (top: [CGFloat], bottom: [CGFloat]) {
            ([0.36, 0.78, 0.56], [0.13, 0.55, 0.42])
        }

        /// The layers, front first, as Icon Composer lists them.
        public var layers: [Layer] {
            switch self {
            case .toggleSwitch:
                [Layer(name: "knob", draw: AppIconDrawing.knob),
                 Layer(name: "track", draw: AppIconDrawing.track)]
            case .windowKeptIn:
                [Layer(name: "arrows", draw: AppIconDrawing.arrows),
                 Layer(name: "window", draw: AppIconDrawing.window)]
            }
        }
    }

    /// One layer of the icon: a name for its image, and a routine that draws it on a clear,
    /// canvas-sized context with y pointing up.
    public struct Layer: Sendable {
        public let name: String
        public let draw: @Sendable (CGContext) -> Void
    }

    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let faint = CGColor(red: 1, green: 1, blue: 1, alpha: 0.32)

    // MARK: Design 1, the switch

    /// The switch's pill, centered, 640 by 340.
    static let trackRect = CGRect(x: 192, y: 342, width: 640, height: 340)

    @Sendable static func track(_ context: CGContext) {
        let radius = trackRect.height / 2
        let path = CGPath(roundedRect: trackRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.addPath(path)
        context.setFillColor(faint)
        context.fillPath()
        context.addPath(CGPath(
            roundedRect: trackRect.insetBy(dx: 14, dy: 14), cornerWidth: radius - 14, cornerHeight: radius - 14,
            transform: nil))
        context.setStrokeColor(white)
        context.setLineWidth(28)
        context.strokePath()
    }

    @Sendable static func knob(_ context: CGContext) {
        // On: the knob sits at the right end of the track.
        let inset: CGFloat = 46
        let diameter = trackRect.height - inset * 2
        let rect = CGRect(x: trackRect.maxX - inset - diameter, y: trackRect.minY + inset, width: diameter, height: diameter)
        context.setFillColor(white)
        context.fillEllipse(in: rect)
    }

    // MARK: Design 2, the window kept in

    static let windowRect = CGRect(x: 322, y: 352, width: 380, height: 320)

    @Sendable static func window(_ context: CGContext) {
        let path = CGPath(roundedRect: windowRect, cornerWidth: 44, cornerHeight: 44, transform: nil)
        context.addPath(path)
        context.setFillColor(faint)
        context.fillPath()
        context.addPath(CGPath(roundedRect: windowRect.insetBy(dx: 12, dy: 12), cornerWidth: 32, cornerHeight: 32, transform: nil))
        context.setStrokeColor(white)
        context.setLineWidth(24)
        context.strokePath()
        // The title bar's line.
        context.move(to: CGPoint(x: windowRect.minX + 12, y: windowRect.maxY - 80))
        context.addLine(to: CGPoint(x: windowRect.maxX - 12, y: windowRect.maxY - 80))
        context.strokePath()
    }

    @Sendable static func arrows(_ context: CGContext) {
        context.setStrokeColor(white)
        context.setLineWidth(30)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        // From each corner of the safe area toward the window's matching corner.
        let corners: [(CGPoint, CGPoint)] = [
            (CGPoint(x: 196, y: 828), CGPoint(x: windowRect.minX - 34, y: windowRect.maxY + 34)),
            (CGPoint(x: 828, y: 828), CGPoint(x: windowRect.maxX + 34, y: windowRect.maxY + 34)),
            (CGPoint(x: 196, y: 196), CGPoint(x: windowRect.minX - 34, y: windowRect.minY - 34)),
            (CGPoint(x: 828, y: 196), CGPoint(x: windowRect.maxX + 34, y: windowRect.minY - 34)),
        ]
        for (from, to) in corners {
            context.move(to: from)
            context.addLine(to: to)
            // The head: two short strokes back from the tip, along the axes.
            let dx: CGFloat = from.x < to.x ? -1 : 1
            let dy: CGFloat = from.y < to.y ? -1 : 1
            context.move(to: CGPoint(x: to.x + dx * 64, y: to.y))
            context.addLine(to: to)
            context.addLine(to: CGPoint(x: to.x, y: to.y + dy * 64))
        }
        context.strokePath()
    }

    // MARK: Output

    /// One layer drawn on a clear canvas.
    public static func image(of layer: Layer) -> CGImage? {
        let size = Int(canvas)
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        layer.draw(context)
        return context.makeImage()
    }

    /// The Icon Composer file's `icon.json` for a design.
    public static func iconJSON(for design: Design) -> String {
        iconJSON(gradient: design.gradient, layers: design.layers)
    }

    /// The Icon Composer file's `icon.json` for a background gradient and layers, front first.
    public static func iconJSON(gradient: (top: [CGFloat], bottom: [CGFloat]), layers: [Layer]) -> String {
        func color(_ c: [CGFloat]) -> String {
            "srgb:" + (c + [1]).map { String(format: "%.5f", Double($0)) }.joined(separator: ",")
        }
        let layers = layers.map {
            """
                    {
                      "image-name" : "\($0.name).png",
                      "name" : "\($0.name)"
                    }
            """
        }.joined(separator: ",\n")
        return """
        {
          "fill" : {
            "linear-gradient" : [
              "\(color(gradient.top))",
              "\(color(gradient.bottom))"
            ]
          },
          "groups" : [
            {
              "layers" : [
        \(layers)
              ],
              "shadow" : {
                "kind" : "neutral",
                "opacity" : 0.5
              },
              "translucency" : {
                "enabled" : false,
                "value" : 0.5
              }
            }
          ],
          "supported-platforms" : {
            "squares" : [
              "macOS"
            ]
          }
        }

        """
    }
}

/// The Apps Menu's icon, the one the Dock shows beside the Finder: a grid of four squares on a
/// dark tile, the same mark as the simplification's symbol in Settings. Drawn like the app's
/// own icon: `scripts/render-icon.sh` writes it to `Resources/AppsMenuIcon.icon`, and
/// `scripts/bundle.sh` compiles it into the Apps Menu app.
public enum AppsMenuIconDrawing {
    /// A dark graphite, as drawn in the design, so the white squares read at Dock size.
    public static let gradient: (top: [CGFloat], bottom: [CGFloat]) = ([0.31, 0.33, 0.37], [0.11, 0.12, 0.14])

    public static let layers: [AppIconDrawing.Layer] = [AppIconDrawing.Layer(name: "squares", draw: squares)]

    /// Four rounded squares, 2 by 2, centered on the canvas.
    public static let square: CGFloat = 236
    public static let gap: CGFloat = 76

    @Sendable static func squares(_ context: CGContext) {
        let total = square * 2 + gap
        let origin = (AppIconDrawing.canvas - total) / 2
        context.setFillColor(AppIconDrawing.white)
        for row in 0..<2 {
            for column in 0..<2 {
                let rect = CGRect(
                    x: origin + CGFloat(column) * (square + gap), y: origin + CGFloat(row) * (square + gap),
                    width: square, height: square)
                context.addPath(CGPath(roundedRect: rect, cornerWidth: 58, cornerHeight: 58, transform: nil))
            }
        }
        context.fillPath()
    }

    public static var iconJSON: String { AppIconDrawing.iconJSON(gradient: gradient, layers: layers) }
}
