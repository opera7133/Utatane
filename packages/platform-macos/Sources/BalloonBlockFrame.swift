import CoreGraphics
import Foundation
import UtataneBalloon
import UtataneSakuraScript

/// A complete grid of positioned full-block glyphs in a SakuraScript quick section.
struct BalloonBlockFrame {
    private struct Run {
        let x: Int
        let y: Int
        let blocks: Int
        let color: BalloonColor
    }

    struct Image {
        let pixels: CGImage
        let size: CGSize
    }

    private let runs: [Run]
    let tokenCount: Int
    let lastColor: BalloonColor

    static func read(_ tokens: some Sequence<SakuraScriptToken>) -> Self? {
        var runs: [Run] = []
        var position: (x: Int, y: Int)?
        var color: BalloonColor?
        var tokenCount = 0
        for token in tokens {
            tokenCount += 1
            switch token {
            case let .cursorMove(x, y):
                guard position == nil, let x = pixel(x), let y = pixel(y) else { return nil }
                position = (x, y)
            case let .font(name, arguments) where name == "color":
                guard position != nil, arguments.count == 3,
                      let red = UInt8(arguments[0]), let green = UInt8(arguments[1]), let blue = UInt8(arguments[2])
                else { return nil }
                color = BalloonColor(red: Int(red), green: Int(green), blue: Int(blue))
            case let .text(text):
                let scalars = text.unicodeScalars
                guard let location = position, let color,
                      !scalars.isEmpty, scalars.count <= 2048,
                      scalars.allSatisfy({ $0.value == 0x2588 }), runs.count < 262_144
                else { return nil }
                runs.append(Run(x: location.x, y: location.y, blocks: scalars.count, color: color))
                position = nil
            case let .quickSection(enabled) where enabled != true:
                guard position == nil, let first = runs.first, first.x == 0, first.y == 0,
                      let color
                else { return nil }
                return Self(runs: runs, tokenCount: tokenCount, lastColor: color)
            default:
                return nil
            }
        }
        return nil
    }

    func makeImage(fitting canvas: CGSize) -> Image? {
        guard let pitch = runs.first(where: { $0.y > 0 })?.y,
              let last = runs.last, CGFloat(last.y + pitch) <= canvas.height.rounded(),
              let canvasWidth = Int(exactly: min(4096, canvas.width.rounded())), canvasWidth > 0
        else { return nil }

        var minimumWidth = 0
        var maximumWidth = canvasWidth
        for (index, run) in runs.enumerated() {
            guard run.x.isMultiple(of: pitch) else { return nil }
            // Odd-length runs emit the same number of full blocks as runs one cell wider.
            // The next cursor position gives the exact end of every interior run.
            let limit = run.x + (run.blocks * 2) * pitch
            let minimumEnd = limit - pitch
            if index + 1 < runs.count {
                let next = runs[index + 1]
                if next.y == run.y {
                    guard (minimumEnd ... limit).contains(next.x) else { return nil }
                    continue
                }
                guard next.x == 0, next.y == run.y + pitch else { return nil }
            }
            minimumWidth = max(minimumWidth, minimumEnd)
            maximumWidth = min(maximumWidth, limit)
        }
        let width = maximumWidth / pitch
        let height = last.y / pitch + 1
        guard width * pitch >= minimumWidth, width > 0, height > 1,
              width * height <= 262_144
        else { return nil }

        var pixels = [UInt32](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBufferPointer { buffer in
            for (index, run) in runs.enumerated() {
                let column = run.x / pitch
                let next = index + 1 < runs.count ? runs[index + 1] : nil
                let endColumn = next.flatMap { $0.y == run.y ? $0.x / pitch : nil } ?? width
                let offset = run.y / pitch * width + column
                let rgb = UInt32(run.color.red) << 16 | UInt32(run.color.green) << 8 | UInt32(run.color.blue)
                buffer.baseAddress?.advanced(by: offset).update(repeating: 0xFF00_0000 | rgb, count: endColumn - column)
            }
        }
        let bytes = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: bytes as CFData),
              let image = CGImage(
                  width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              )
        else { return nil }
        return Image(pixels: image, size: CGSize(width: width * pitch, height: height * pitch))
    }

    private static func pixel(_ coordinate: SakuraScriptBalloonCoordinate?) -> Int? {
        guard let coordinate, !coordinate.isRelative, coordinate.unit == .pixel,
              let value = Int(exactly: coordinate.value), (0 ... 4095).contains(value)
        else { return nil }
        return value
    }
}
