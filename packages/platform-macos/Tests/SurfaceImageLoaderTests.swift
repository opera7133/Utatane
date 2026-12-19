import AppKit
import Foundation
import ImageIO
import Testing
import UtataneCore
@testable import UtatanePlatformMacOS
import UtataneShell

@Test
@MainActor
func `uses top left pixel as transparency key without PNA`() throws {
    let source = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 2,
        pixelsHigh: 2,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 8,
        bitsPerPixel: 32
    ))
    let keyColor = NSColor(deviceRed: 1, green: 0, blue: 1, alpha: 1)
    let contentColor = NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)
    let nonKeyColor = NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1)
    for y in 0 ..< 2 {
        for x in 0 ..< 2 {
            source.setColor(nonKeyColor, atX: x, y: y)
        }
    }
    source.setColor(keyColor, atX: 0, y: 0)
    source.setColor(keyColor, atX: 1, y: 1)
    source.setColor(contentColor, atX: 1, y: 0)
    // Simulates a 400 DPI image: 2 px is only 0.36 pt at 72 points per inch.
    source.size = NSSize(width: 0.36, height: 0.36)
    let sourceImage = NSImage(size: source.size)
    sourceImage.addRepresentation(source)

    let image = try SurfaceImageLoader().applyingTopLeftTransparency(to: sourceImage)
    #expect(image.size == NSSize(width: 2, height: 2))
    let tiff = try #require(image.tiffRepresentation)
    let output = try #require(NSBitmapImageRep(data: tiff))
    #expect((output.colorAt(x: 0, y: 0)?.alphaComponent ?? 1) == 0)
    #expect((output.colorAt(x: 1, y: 1)?.alphaComponent ?? 1) == 0)
    #expect((output.colorAt(x: 0, y: 1)?.alphaComponent ?? 0) > 0.9)
    #expect((output.colorAt(x: 1, y: 0)?.alphaComponent ?? 0) > 0.9)
}

@Test
@MainActor
func `preserves embedded alpha instead of keying opaque pixels with the same decoded color`() throws {
    let source = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 2,
        pixelsHigh: 1,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 8,
        bitsPerPixel: 32
    ))
    source.setColor(NSColor(deviceRed: 0.8, green: 0.8, blue: 0.8, alpha: 0), atX: 0, y: 0)
    source.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1), atX: 1, y: 0)
    let sourceImage = NSImage(size: NSSize(width: 2, height: 1))
    sourceImage.addRepresentation(source)

    let image = try SurfaceImageLoader().applyingTopLeftTransparency(to: sourceImage)
    let tiff = try #require(image.tiffRepresentation)
    let output = try #require(NSBitmapImageRep(data: tiff))
    #expect((output.colorAt(x: 0, y: 0)?.alphaComponent ?? 1) == 0)
    #expect((output.colorAt(x: 1, y: 0)?.alphaComponent ?? 0) > 0.9)
}

@Test
@MainActor
func `preserves APNG frames and timing when the animation uses alpha`() throws {
    let data = try #require(Data(base64Encoded: animatedPNGBase64))
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appending(path: "surface0.apng")
    try data.write(to: url)

    let loader = SurfaceImageLoader()
    let image = try loader.load(SurfaceAsset(id: 0, imageURL: url, alphaMaskURL: nil))
    let representation = try #require(image.representations.first as? NSBitmapImageRep)
    let duration = try #require(representation.value(forProperty: .currentFrameDuration) as? Double)

    #expect(loader.frameCount(of: image) == 2)
    #expect(abs(duration - 0.2) < 0.001)
}

@Test
@MainActor
func `loads animated GIF and WebP surface images`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let gifURL = directory.appending(path: "surface0.gif")
    let webPURL = directory.appending(path: "element.webp")
    try makeAnimatedGIFData(durations: [0.1, 0.2]).write(to: gifURL)
    try #require(Data(base64Encoded: webPBase64)).write(to: webPURL)

    let loader = SurfaceImageLoader()
    let gif = try loader.load(SurfaceAsset(id: 0, imageURL: gifURL, alphaMaskURL: nil))
    let webP = try loader.load(SurfaceAsset(id: -1, imageURL: webPURL, alphaMaskURL: nil))

    #expect(loader.frameCount(of: gif) == 2)
    #expect(gif.size == NSSize(width: 1, height: 1))
    #expect(webP.size == NSSize(width: 2, height: 2))
    let composited = loader.composite(base: webP, overlay: gif, x: 0, y: 0)
    #expect(loader.frameCount(of: composited) == 2)
}

@Test
@MainActor
func `preserves APNG frames and timing after applying a PNA mask`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let imageURL = directory.appending(path: "surface0.apng")
    let maskURL = directory.appending(path: "surface0.pna")
    try #require(Data(base64Encoded: animatedPNGBase64)).write(to: imageURL)
    try makeMaskPNG(width: 4, height: 4, transparentAt: (x: 0, y: 0)).write(to: maskURL)

    let loader = SurfaceImageLoader()
    let image = try loader.load(SurfaceAsset(id: 0, imageURL: imageURL, alphaMaskURL: maskURL))
    let representation = try #require(image.representations.first as? NSBitmapImageRep)

    #expect(loader.frameCount(of: image) == 2)
    #expect(representation.pixelsWide == 4)
    #expect(representation.pixelsHigh == 4)
    representation.setProperty(.currentFrame, withValue: 0)
    #expect(abs((representation.value(forProperty: .currentFrameDuration) as? Double ?? 0) - 0.2) < 0.001)
    let firstFrame = try #require(representation.currentFrameBitmap)
    #expect((firstFrame.colorAt(x: 0, y: 0)?.alphaComponent ?? 1) < 0.1)
}

@Test
@MainActor
func `PNA uses top left alignment and multiplies embedded alpha`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let imageURL = directory.appending(path: "surface0.png")
    let maskURL = directory.appending(path: "surface0.pna")
    let image = try makeTestImage(colors: [
        NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 0.5),
        NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1)
    ])
    let source = try #require(image.representations.first as? NSBitmapImageRep)
    try #require(source.representation(using: .png, properties: [:])).write(to: imageURL)
    let mask = try makeTestImage(colors: [NSColor(deviceRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)])
    let maskBitmap = try #require(mask.representations.first as? NSBitmapImageRep)
    try #require(maskBitmap.representation(using: .png, properties: [:])).write(to: maskURL)

    let masked = try SurfaceImageLoader().load(SurfaceAsset(id: 0, imageURL: imageURL, alphaMaskURL: maskURL))
    let result = try #require(masked.representations.first as? NSBitmapImageRep)
    #expect(abs((result.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) - 0.25) < 0.02)
    #expect((result.colorAt(x: 0, y: 0)?.redComponent ?? 0) > 0.98)
    #expect((result.colorAt(x: 1, y: 0)?.alphaComponent ?? 1) < 0.01)
}

@Test
@MainActor
func `preserves APNG frames and timing while compositing a static element`() throws {
    let data = try #require(Data(base64Encoded: animatedPNGBase64))
    let animated = try #require(NSImage(data: data))
    let overlay = try makeTestImage(colors: [NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1)])
    let loader = SurfaceImageLoader()

    let image = loader.composite(base: animated, overlay: overlay, x: 0, y: 0)
    let representation = try #require(image.representations.first as? NSBitmapImageRep)

    #expect(loader.frameCount(of: image) == 2)
    #expect(representation.pixelsWide == 4)
    #expect(representation.pixelsHigh == 4)
    representation.setProperty(.currentFrame, withValue: 0)
    #expect(abs((representation.value(forProperty: .currentFrameDuration) as? Double ?? 0) - 0.2) < 0.001)
    let firstFrame = try #require(representation.currentFrameBitmap)
    #expect(firstFrame.containsOpaqueRedPixel)
    #expect(firstFrame.containsOpaqueGreenPixel)
    representation.setProperty(.currentFrame, withValue: 1)
    let secondFrame = try #require(representation.currentFrameBitmap)
    #expect(secondFrame.containsOpaqueBluePixel)
    #expect(secondFrame.containsOpaqueGreenPixel)
}

@Test
@MainActor
func `merges APNG layers that use different frame timelines`() throws {
    let base = try makeAnimatedTestImage(durations: [0.1, 0.2])
    let overlay = try makeAnimatedTestImage(durations: [0.15, 0.15])

    let loader = SurfaceImageLoader()
    let image = loader.composite(base: base, overlay: overlay, x: 0, y: 0)
    let representation = try #require(image.representations.first as? NSBitmapImageRep)

    let frameCount = loader.frameCount(of: image)
    #expect(frameCount > 2)
    for index in 0 ..< frameCount {
        representation.setProperty(.currentFrame, withValue: index)
        #expect((representation.value(forProperty: .currentFrameDuration) as? Double ?? 0) > 0)
    }
}

@Test
@MainActor
func `asis loading ignores embedded alpha and PNA`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let imageURL = directory.appending(path: "surface0.png")
    let maskURL = directory.appending(path: "surface0.pna")
    let source = try makeTestImage(colors: [
        NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 0),
        NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 0.5)
    ])
    let sourceRepresentation = try #require(source.representations.first as? NSBitmapImageRep)
    try #require(sourceRepresentation.representation(using: .png, properties: [:])).write(to: imageURL)
    try makeMaskPNG(width: 2, height: 1, transparentAt: (x: 0, y: 0)).write(to: maskURL)

    let image = try SurfaceImageLoader().load(
        SurfaceAsset(id: 0, imageURL: imageURL, alphaMaskURL: maskURL),
        ignoresTransparency: true
    )
    let output = try #require(image.representations.first as? NSBitmapImageRep)

    #expect((output.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) > 0.9)
    #expect((output.colorAt(x: 1, y: 0)?.alphaComponent ?? 0) > 0.9)
}

@Test
func `maps both SERIKO overlay fast spellings to source atop`() {
    #expect(surfaceCompositingOperation(for: "overlay") == .sourceOver)
    #expect(surfaceCompositingOperation(for: "overlay-fast") == .sourceAtop)
    #expect(surfaceCompositingOperation(for: "overlayfast") == .sourceAtop)
}

@Test
func `maps asis animation drawing to an overlay operation`() {
    #expect(surfaceCompositingOperation(for: "asis") == nil)
    #expect(animationCompositingOperation(for: "asis") == .sourceOver)
}

@Test
func `maps SERIKO blend and mask methods to native compositing`() {
    #expect(surfaceCompositingOperation(for: "blend-multiply") == .multiply)
    #expect(surfaceCompositingOperation(for: "blend-multiply-fast") == .multiply)
    #expect(surfaceCompositingOperation(for: "overlaymultiply") == .multiply)
    #expect(surfaceCompositingOperation(for: "blend-screen") == .screen)
    #expect(surfaceCompositingOperation(for: "blend-overlay") == .overlay)
    #expect(surfaceCompositingOperation(for: "blend-add-glow-fast") == .plusLighter)
    #expect(surfaceCompositingOperation(for: "blend-soft-light") == .softLight)
    #expect(surfaceCompositingOperation(for: "blend-color-dodge") == .colorDodge)
    #expect(surfaceCompositingOperation(for: "blend-color-burn") == .colorBurn)
    #expect(surfaceCompositingOperation(for: "blend-difference") == .difference)
    #expect(surfaceCompositingOperation(for: "blend-exclusion-fast") == .exclusion)
    #expect(surfaceCompositingOperation(for: "replace") == .copy)
    #expect(surfaceCompositingOperation(for: "interpolate") == .destinationOver)
    #expect(surfaceCompositingOperation(for: "reduce") == .destinationIn)
    #expect(surfaceCompositingOperation(for: "asis") == nil)
}

@Test
func `multiply fast clips the overlay to the base alpha`() throws {
    let base = try makeTestImage(colors: [
        NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 0),
        NSColor(deviceRed: 1, green: 1, blue: 1, alpha: 1)
    ])
    let overlay = try makeTestImage(colors: [
        NSColor(deviceRed: 0.5, green: 0.25, blue: 0.25, alpha: 1),
        NSColor(deviceRed: 0.5, green: 0.25, blue: 0.25, alpha: 1)
    ])

    let image = SurfaceImageLoader().composite(
        base: base,
        overlay: overlay,
        x: 0,
        y: 0,
        operation: .multiply,
        clipsToBaseAlpha: true
    )
    let data = try #require(image.tiffRepresentation)
    let output = try #require(NSBitmapImageRep(data: data))
    #expect((output.colorAt(x: 0, y: 0)?.alphaComponent ?? 1) < 0.1)
    #expect((output.colorAt(x: 1, y: 0)?.redComponent ?? 0) > 0.4)
    #expect((output.colorAt(x: 1, y: 0)?.redComponent ?? 1) < 0.6)
}

@Test
func `self alpha falls back to the top left key for a PNG without alpha`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appending(path: "surface0.png")
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 2,
        pixelsHigh: 1,
        bitsPerSample: 8,
        samplesPerPixel: 3,
        hasAlpha: false,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 6,
        bitsPerPixel: 24
    ))
    let bytes = try #require(bitmap.bitmapData)
    bytes[0] = 255
    bytes[1] = 255
    bytes[2] = 255
    bytes[3] = 0
    bytes[4] = 0
    bytes[5] = 0
    try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)

    let image = try SurfaceImageLoader().load(
        SurfaceAsset(id: 0, imageURL: url, alphaMaskURL: nil),
        usesSelfAlpha: true
    )
    let data = try #require(image.tiffRepresentation)
    let output = try #require(NSBitmapImageRep(data: data))
    #expect((output.colorAt(x: 0, y: 0)?.alphaComponent ?? 1) < 0.1)
    #expect((output.colorAt(x: 1, y: 0)?.alphaComponent ?? 0) > 0.9)
}

@Test
@MainActor
func `full self alpha keeps a PNG without alpha opaque`() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appending(path: "surface0.png")
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 2,
        pixelsHigh: 1,
        bitsPerSample: 8,
        samplesPerPixel: 3,
        hasAlpha: false,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 6,
        bitsPerPixel: 24
    ))
    let bytes = try #require(bitmap.bitmapData)
    bytes[0] = 255
    bytes[1] = 255
    bytes[2] = 255
    bytes[3] = 0
    bytes[4] = 0
    bytes[5] = 0
    try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)

    let image = try SurfaceImageLoader().load(
        SurfaceAsset(id: 0, imageURL: url, alphaMaskURL: nil),
        usesSelfAlpha: true,
        usesFullSelfAlpha: true
    )
    let data = try #require(image.tiffRepresentation)
    let output = try #require(NSBitmapImageRep(data: data))
    #expect((output.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) > 0.9)
    #expect((output.colorAt(x: 1, y: 0)?.alphaComponent ?? 0) > 0.9)
}

@Test
@MainActor
func `overlay fast clips the new layer to the base alpha`() throws {
    let base = try makeTestImage(colors: [
        NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1),
        NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 0)
    ])
    let overlay = try makeTestImage(colors: [
        NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1),
        NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1)
    ])

    let image = SurfaceImageLoader().composite(
        base: base,
        overlay: overlay,
        x: 0,
        y: 0,
        operation: .sourceAtop
    )
    let data = try #require(image.tiffRepresentation)
    let output = try #require(NSBitmapImageRep(data: data))

    #expect((output.colorAt(x: 0, y: 0)?.greenComponent ?? 0) > 0.9)
    #expect((output.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) > 0.9)
    #expect((output.colorAt(x: 1, y: 0)?.alphaComponent ?? 1) < 0.1)
}

private func makeTestImage(colors: [NSColor]) throws -> NSImage {
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: colors.count,
        pixelsHigh: 1,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: colors.count * 4,
        bitsPerPixel: 32
    ))
    for (x, color) in colors.enumerated() {
        bitmap.setColor(color, atX: x, y: 0)
    }
    bitmap.size = NSSize(width: colors.count, height: 1)
    let image = NSImage(size: bitmap.size)
    image.addRepresentation(bitmap)
    return image
}

private func makeAnimatedTestImage(durations: [TimeInterval]) throws -> NSImage {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(
        data,
        "public.png" as CFString,
        durations.count,
        nil
    ))
    CGImageDestinationSetProperties(destination, [
        kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]
    ] as CFDictionary)
    let colors = [
        NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1),
        NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1)
    ]
    for (index, duration) in durations.enumerated() {
        let frame = try makeTestImage(colors: [colors[index % colors.count]])
        let image = try #require(frame.cgImage(forProposedRect: nil, context: nil, hints: nil))
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyPNGDictionary: [
                kCGImagePropertyAPNGDelayTime: duration,
                kCGImagePropertyAPNGUnclampedDelayTime: duration
            ]
        ] as CFDictionary)
    }
    #expect(CGImageDestinationFinalize(destination))
    return try #require(NSImage(data: data as Data))
}

private func makeAnimatedGIFData(durations: [TimeInterval]) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(
        data,
        "com.compuserve.gif" as CFString,
        durations.count,
        nil
    ))
    CGImageDestinationSetProperties(destination, [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
    ] as CFDictionary)
    let colors = [
        NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1),
        NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1)
    ]
    for (index, duration) in durations.enumerated() {
        let frame = try makeTestImage(colors: [colors[index % colors.count]])
        let image = try #require(frame.cgImage(forProposedRect: nil, context: nil, hints: nil))
        CGImageDestinationAddImage(destination, image, [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: duration,
                kCGImagePropertyGIFUnclampedDelayTime: duration
            ]
        ] as CFDictionary)
    }
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

private func makeMaskPNG(
    width: Int,
    height: Int,
    transparentAt pixel: (x: Int, y: Int)
) throws -> Data {
    let bitmap = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 3,
        hasAlpha: false,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: width * 3,
        bitsPerPixel: 24
    ))
    for y in 0 ..< height {
        for x in 0 ..< width {
            let color = x == pixel.x && y == pixel.y
                ? NSColor(deviceWhite: 0, alpha: 1)
                : NSColor(deviceWhite: 1, alpha: 1)
            bitmap.setColor(color, atX: x, y: y)
        }
    }
    return try #require(bitmap.representation(using: .png, properties: [:]))
}

private extension NSBitmapImageRep {
    var currentFrameBitmap: NSBitmapImageRep? {
        cgImage.map(NSBitmapImageRep.init(cgImage:))
    }

    var containsOpaqueRedPixel: Bool {
        containsOpaquePixel {
            $0.redComponent > 0.8
                && $0.redComponent > $0.greenComponent * 3
                && $0.redComponent > $0.blueComponent * 3
        }
    }

    var containsOpaqueGreenPixel: Bool {
        containsOpaquePixel {
            $0.greenComponent > 0.8
                && $0.greenComponent > $0.redComponent * 3
                && $0.greenComponent > $0.blueComponent * 3
        }
    }

    var containsOpaqueBluePixel: Bool {
        containsOpaquePixel {
            $0.blueComponent > 0.8
                && $0.blueComponent > $0.redComponent * 3
                && $0.blueComponent > $0.greenComponent * 3
        }
    }

    private func containsOpaquePixel(matching predicate: (NSColor) -> Bool) -> Bool {
        for y in 0 ..< pixelsHigh {
            for x in 0 ..< pixelsWide {
                guard let color = colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if color.alphaComponent > 0.9, predicate(color) {
                    return true
                }
            }
        }
        return false
    }
}

let animatedPNGBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAACXBIWXMAAAAAAAAAAQCEeRdzAAAACGFjVEwAAAACAAAAAPONk3AAAAAaZmNUTAAAAAAAAAAEAAAABAAAAAAAAAAAAAEABQAAXC5E3AAAACRJREFUeJxjfMPF8J8BCKLc7BlBNAsDGmCJcIfI8PzgYcCqAgDqiATS2a3PlwAAABpmY1RMAAAAAQAAAAQAAAAEAAAAAAAAAAAAAQAFAADHXa4IAAAAJGZkQVQAAAACeJxj1BVUZACBt7zfwTQLAxpggcm8fvTkP1YVAB/oB//52BKiAAAAAElFTkSuQmCC"
let webPBase64 = "UklGRjwAAABXRUJQVlA4IDAAAADQAQCdASoCAAIAAgA0JaACdLoB+AADsAD+8MQL/yC5YXXI1/8gP+QH/ID/+PIAAAA="

@Test @MainActor
func `fast color effects preserve the holes used by interpolated meters`() throws {
    let base = try makeTestImage(colors: [
        NSColor(deviceRed: 0.3, green: 0.6, blue: 0.9, alpha: 1),
        NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 0)
    ])
    let red = NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1)
    let overlay = try makeTestImage(colors: [red, red])
    for method in ["blend-hue-fast", "blend-darken-fast", "blend-screen-fast", "blend-color-fast"] {
        let image = try SurfaceImageLoader().composite(base: base, overlay: overlay, x: 0, y: 0,
                                                       operation: #require(surfaceCompositingOperation(for: method)), clipsToBaseAlpha: surfaceCompositingClipsToBaseAlpha(method))
        let data = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: data))
        #expect(bitmap.colorAt(x: 0, y: 0)?.alphaComponent ?? 0 > 0.9, "\(method)")
        #expect(bitmap.colorAt(x: 1, y: 0)?.alphaComponent ?? 1 < 0.1, "\(method)")
    }
}

@Test @MainActor func `surface element clipping and opacity crop the image without mutating the source`() throws {
    let source = try makeTestImage(colors: [
        NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1),
        NSColor(deviceRed: 0, green: 1, blue: 0, alpha: 1),
        NSColor(deviceRed: 0, green: 0, blue: 1, alpha: 1)
    ])
    let loader = SurfaceImageLoader()
    let clipped = loader.applyingDrawingOptions(to: source, clipping: SurfaceRect(left: 1, top: 0, right: 2, bottom: 1), alpha: 128)
    #expect(clipped.size == NSSize(width: 1, height: 1))
    let color = try #require(clipped.colorAtCenter())
    #expect(color.greenComponent > 0.9)
    #expect(abs(color.alphaComponent - 128.0 / 255) < 0.01)
    #expect(source.size == NSSize(width: 3, height: 1))
    let empty = loader.applyingDrawingOptions(to: source, clipping: SurfaceRect(left: 5, top: 0, right: 6, bottom: 1), alpha: 255)
    #expect(empty.colorAtCenter()?.alphaComponent == 0)
}

@Test @MainActor func `batched overlay runs preserve clipped blend order and transparent holes`() throws {
    func image(_ color: NSColor, width: Int = 4) throws -> NSImage {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32))
        for y in 0 ..< 4 {
            for x in 0 ..< width {
                bitmap.setColor(color, atX: x, y: y)
            }
        }
        let result = NSImage(size: NSSize(width: width, height: 4)); result.addRepresentation(bitmap); return result
    }
    let base = try image(.clear)
    let layers: [SurfaceImageLoader.CompositeLayer] = try [
        .init(image: image(.red, width: 2), x: 0, y: 0, operation: .sourceOver, clipsToBaseAlpha: false),
        .init(image: image(.green, width: 1), x: 1, y: 0, operation: .sourceOver, clipsToBaseAlpha: false),
        .init(image: image(.gray), x: 0, y: 0, operation: .darken, clipsToBaseAlpha: true),
        .init(image: image(.blue, width: 1), x: 0, y: 0, operation: .sourceOver, clipsToBaseAlpha: false),
        .init(image: image(.white, width: 1), x: 1, y: 0, operation: .destinationOver, clipsToBaseAlpha: false)
    ]
    let loader = SurfaceImageLoader()
    let expected = layers.reduce(base) { loader.composite(base: $0, overlay: $1.image, x: $1.x, y: $1.y, operation: $1.operation, clipsToBaseAlpha: $1.clipsToBaseAlpha) }
    let actual = loader.composite(base: base, layers: layers)
    let actualData = try #require(actual.tiffRepresentation)
    let expectedData = try #require(expected.tiffRepresentation)
    let a = try #require(NSBitmapImageRep(data: actualData))
    let b = try #require(NSBitmapImageRep(data: expectedData))
    for y in 0 ..< 4 {
        for x in 0 ..< 4 {
            let first = try #require(a.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
            let second = try #require(b.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
            #expect(abs(first.alphaComponent - second.alphaComponent) < 0.01)
            #expect(abs(first.redComponent - second.redComponent) < 0.01)
            #expect(abs(first.greenComponent - second.greenComponent) < 0.01)
            #expect(abs(first.blueComponent - second.blueComponent) < 0.01)
        }
    }
}

@Test(arguments: ["bmp", "jpg", "jpeg"])
@MainActor
func `legacy surface formats`(ext: String) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 48, bitsPerPixel: 24))
    for y in 0 ..< 8 {
        for x in 0 ..< 16 {
            let level: CGFloat = x < 8 ? 1 : 0
            rep.setColor(NSColor(deviceRed: level, green: level, blue: level, alpha: 1), atX: x, y: y)
        }
    }
    let data = try #require(rep.representation(using: ext == "bmp" ? .bmp : .jpeg, properties: [:]))
    try data.write(to: root.appending(path: "surface0." + ext))
    let loader = ShellLoader()
    let asset = try loader.loadSurface(id: 0, from: root)
    let part = try loader.loadAnimation(filename: "surface0." + ext, from: root)
    #expect(try SurfaceImageLoader().importAnimation(at: part).image.size.width == 16)
    let image = try SurfaceImageLoader().load(asset)
    let pixelsData = try #require(image.tiffRepresentation)
    let pixels = try #require(NSBitmapImageRep(data: pixelsData))
    #expect(pixels.colorAt(x: 0, y: 0)?.alphaComponent == 0)
    #expect(pixels.colorAt(x: 15, y: 0)?.alphaComponent == 1)
    let png = try #require(rep.representation(using: .png, properties: [:]))
    try png.write(to: root.appending(path: "surface0.pna"))
    let element = try loader.loadElement(filename: "surface0", from: root)
    #expect(element.imageURL.pathExtension == ext)
    let masked = try SurfaceImageLoader().load(element)
    let maskedPixelsData = try #require(masked.tiffRepresentation)
    let maskedPixels = try #require(NSBitmapImageRep(data: maskedPixelsData))
    #expect(maskedPixels.colorAt(x: 0, y: 0)?.alphaComponent == 1)
    #expect(maskedPixels.colorAt(x: 15, y: 0)?.alphaComponent == 0)
    try png.write(to: root.appending(path: "surface0.png"))
    #expect(try loader.loadSurface(id: 0, from: root).imageURL.pathExtension == "png")
}

@Test(arguments: ["bmp", "jpeg"])
@MainActor func `reject oversized surface before decoding`(ext: String) throws {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "." + ext)
    defer { try? FileManager.default.removeItem(at: url) }
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 24, bitsPerPixel: 24))
    var data = try #require(rep.representation(using: ext == "bmp" ? .bmp : .jpeg, properties: [:]))
    if ext == "bmp" {
        data.replaceSubrange(18 ..< 26, with: [1, 32, 0, 0, 0, 32, 0, 0])
    } else {
        let start = try #require(data.range(of: Data([0xFF, 0xC0]))).lowerBound
        data.replaceSubrange(start + 5 ..< start + 9, with: [32, 0, 32, 1])
    }
    try data.write(to: url)
    let loader = SurfaceImageLoader()
    let asset = SurfaceAsset(id: 0, imageURL: url, alphaMaskURL: nil)
    #expect(throws: SurfaceImageError.self) { try loader.load(asset) }
    #expect(throws: SurfaceImageError.self) { try loader.load(asset, ignoresTransparency: true) }
    #expect(throws: SurfaceImageError.self) { try loader.importAnimation(at: url) }
}
