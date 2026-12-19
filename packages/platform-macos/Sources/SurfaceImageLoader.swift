import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UtataneCore
import UtataneShell

struct SurfaceImageLoader {
    /// Only the two Core Image blend paths need a context. Share it lazily;
    /// ordinary PNG shells should not initialize a GPU rendering context per scope.
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Inspect metadata before AppKit creates any bitmap or walks the transparency key.
    private func checkedImageData(_ url: URL) throws -> Data {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let source = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetCount(source) > 0 else { throw SurfaceImageError.invalidImage(url) }
        var remaining = 8192 * 8192
        for index in 0 ..< CGImageSourceGetCount(source) {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0,
                  width <= remaining / height else { throw SurfaceImageError.invalidImage(url) }
            remaining -= width * height
        }
        return data
    }

    func load(
        _ surface: SurfaceAsset,
        usesSelfAlpha: Bool = false,
        usesFullSelfAlpha: Bool = false,
        ignoresTransparency: Bool = false
    ) throws -> NSImage {
        let data = try checkedImageData(surface.imageURL)
        if ignoresTransparency {
            guard let source = NSImage(data: data) else {
                throw SurfaceImageError.invalidImage(surface.imageURL)
            }
            return try applyingOpaqueAlpha(to: source, sourceURL: surface.imageURL)
        }
        guard let alphaMaskURL = surface.alphaMaskURL else {
            if usesSelfAlpha,
               let source = NSImage(data: data),
               let representation = bestBitmapRepresentation(in: source)
            {
                if representation.hasAlpha {
                    let pixelSize = NSSize(width: representation.pixelsWide, height: representation.pixelsHigh)
                    representation.size = pixelSize
                    let image = NSImage(size: pixelSize)
                    image.addRepresentation(representation)
                    return image
                }
                if usesFullSelfAlpha {
                    return try applyingOpaqueAlpha(to: source, sourceURL: surface.imageURL)
                }
            }
            return try loadUsingTopLeftTransparency(surface.imageURL, data: data)
        }
        guard let source = NSImage(data: data),
              let mask = try NSImage(data: checkedImageData(alphaMaskURL))
        else {
            throw SurfaceImageError.invalidImage(alphaMaskURL)
        }
        return try applyingAlphaMask(source: source, mask: mask, sourceURL: surface.imageURL)
    }

    func applyingOpaqueAlpha(
        to source: NSImage,
        sourceURL: URL = URL(filePath: "surface.png")
    ) throws -> NSImage {
        if let animation = imageAnimation(from: source) {
            let frames = try animation.frames.map {
                try applyingOpaqueAlpha(to: $0, sourceURL: sourceURL)
            }
            if let result = makeAnimatedImage(
                frames: frames,
                durations: animation.durations,
                loopCount: animation.loopCount
            ) {
                return result
            }
        }
        guard let sourceRepresentation = bestBitmapRepresentation(in: source)
            ?? source.cgImage(forProposedRect: nil, context: nil, hints: nil).map({ NSBitmapImageRep(cgImage: $0) })
        else {
            throw SurfaceImageError.invalidImage(sourceURL)
        }
        let width = sourceRepresentation.pixelsWide
        let height = sourceRepresentation.pixelsHigh
        guard let output = makeBitmapRepresentation(width: width, height: height) else {
            throw SurfaceImageError.compositionFailed(sourceURL)
        }
        for y in 0 ..< height {
            for x in 0 ..< width {
                let color = sourceRepresentation.colorAt(x: x, y: y)?
                    .usingColorSpace(.deviceRGB) ?? .black
                output.setColor(NSColor(
                    deviceRed: color.redComponent,
                    green: color.greenComponent,
                    blue: color.blueComponent,
                    alpha: 1
                ), atX: x, y: y)
            }
        }
        output.size = NSSize(width: width, height: height)
        let result = NSImage(size: output.size)
        result.addRepresentation(output)
        return result
    }

    func frameCount(of image: NSImage) -> Int {
        guard let representation = bestBitmapRepresentation(in: image) else { return 1 }
        return max(representation.value(forProperty: .frameCount) as? Int ?? 1, 1)
    }

    func importAnimation(at url: URL) throws -> (image: NSImage, durationMilliseconds: Int) {
        guard let source = try NSImage(data: checkedImageData(url)) else {
            throw SurfaceImageError.invalidImage(url)
        }
        guard let animation = imageAnimation(from: source) else {
            return (source, 100)
        }
        let image = makeAnimatedImage(
            frames: animation.frames,
            durations: animation.durations,
            loopCount: 1
        ) ?? source
        let durationMilliseconds = max(Int((animation.durations.reduce(0, +) * 1000).rounded()), 1)
        return (image, durationMilliseconds)
    }

    struct CompositeLayer {
        let image: NSImage
        let x: Int
        let y: Int
        let operation: NSCompositingOperation
        let clipsToBaseAlpha: Bool
    }

    /// Composite ordinary static overlays into one bitmap, rather than allocating
    /// another full surface for every meter, digit or animation layer.
    func composite(base: NSImage, layers: [CompositeLayer]) -> NSImage {
        guard !layers.isEmpty else { return base }
        guard frameCount(of: base) == 1, layers.allSatisfy({ frameCount(of: $0.image) == 1 }) else {
            return layers.reduce(base) { image, layer in
                composite(base: image, overlay: layer.image, x: layer.x, y: layer.y,
                          operation: layer.operation, clipsToBaseAlpha: layer.clipsToBaseAlpha)
            }
        }
        var result = base
        var start = layers.startIndex
        for index in layers.indices {
            let layer = layers[index]
            guard layer.clipsToBaseAlpha || ![NSCompositingOperation.sourceOver, .destinationOver, .copy].contains(layer.operation) else { continue }
            if start < index {
                result = compositeStatic(base: result, layers: layers[start ..< index])
            }
            result = composite(base: result, overlay: layer.image, x: layer.x, y: layer.y,
                               operation: layer.operation, clipsToBaseAlpha: layer.clipsToBaseAlpha)
            start = index + 1
        }
        return start < layers.endIndex ? compositeStatic(base: result, layers: layers[start...]) : result
    }

    private func compositeStatic(base: NSImage, layers: ArraySlice<CompositeLayer>) -> NSImage {
        if let image = compositeBitmapLayers(base: base, layers: layers) {
            return image
        }
        return rasterizedImage(size: base.size) {
            base.draw(in: NSRect(origin: .zero, size: base.size))
            for layer in layers {
                layer.image.draw(in: NSRect(x: CGFloat(layer.x), y: base.size.height - CGFloat(layer.y) - layer.image.size.height,
                                            width: layer.image.size.width, height: layer.image.size.height),
                                 from: .zero, operation: layer.operation, fraction: 1)
            }
        }
    }

    private func compositeBitmapLayers(base: NSImage, layers: ArraySlice<CompositeLayer>) -> NSImage? {
        guard let baseBitmap = bestBitmapRepresentation(in: base),
              let source = baseBitmap.cgImage,
              base.size == NSSize(width: source.width, height: source.height),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: source.width, height: source.height,
                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.draw(source, in: CGRect(origin: .zero, size: base.size))
        var bitmaps: [ObjectIdentifier: CGImage] = [:]
        for layer in layers {
            let key = ObjectIdentifier(layer.image)
            let bitmap: CGImage
            if let cached = bitmaps[key] {
                bitmap = cached
            } else {
                guard let image = bestBitmapRepresentation(in: layer.image)?.cgImage,
                      layer.image.size == NSSize(width: image.width, height: image.height)
                else { return nil }
                bitmaps[key] = image
                bitmap = image
            }
            let blendMode: CGBlendMode = switch layer.operation {
            case .copy: .copy
            case .destinationOver: .destinationOver
            default: .normal
            }
            context.setBlendMode(blendMode)
            context.draw(bitmap, in: CGRect(
                x: layer.x, y: source.height - layer.y - bitmap.height,
                width: bitmap.width, height: bitmap.height
            ))
        }
        return context.makeImage().map { NSImage(cgImage: $0, size: base.size) }
    }

    func composite(
        base: NSImage,
        overlay: NSImage,
        x: Int,
        y: Int,
        operation: NSCompositingOperation = .sourceOver,
        clipsToBaseAlpha: Bool = false
    ) -> NSImage {
        if let animated = compositeAnimated(
            base: base,
            overlay: overlay,
            x: x,
            y: y,
            operation: operation,
            clipsToBaseAlpha: clipsToBaseAlpha
        ) {
            return animated
        }
        return compositeFrame(
            base: base,
            overlay: overlay,
            x: x,
            y: y,
            operation: operation,
            clipsToBaseAlpha: clipsToBaseAlpha
        )
    }

    private func compositeFrame(
        base: NSImage,
        overlay: NSImage,
        x: Int,
        y: Int,
        operation: NSCompositingOperation,
        clipsToBaseAlpha: Bool
    ) -> NSImage {
        if clipsToBaseAlpha,
           let composited = compositeBlendSourceAtop(base: base, overlay: overlay, x: x, y: y, operation: operation)
        {
            return composited
        }
        if operation == .sourceAtop,
           let composited = compositeSourceAtop(base: base, overlay: overlay, x: x, y: y)
        {
            return composited
        }

        return rasterizedImage(size: base.size) {
            base.draw(in: NSRect(origin: .zero, size: base.size))
            overlay.draw(
                in: NSRect(
                    x: CGFloat(x),
                    y: base.size.height - CGFloat(y) - overlay.size.height,
                    width: overlay.size.width,
                    height: overlay.size.height
                ),
                from: .zero,
                operation: operation,
                fraction: 1
            )
        }
    }

    func applyingDrawingOptions(to image: NSImage, clipping: SurfaceRect?, alpha: Int) -> NSImage {
        guard clipping != nil || alpha != 255 else { return image }
        if clipping == nil, let animation = imageAnimation(from: image),
           let result = makeAnimatedImage(
               frames: animation.frames.map { applyingDrawingOptions(to: $0, clipping: nil, alpha: alpha) },
               durations: animation.durations, loopCount: animation.loopCount
           )
        {
            return result
        }
        let bounds = NSRect(origin: .zero, size: image.size)
        let rect: NSRect
        if let clipping {
            let left = max(0, min(image.size.width, CGFloat(clipping.left)))
            let top = max(0, min(image.size.height, CGFloat(clipping.top)))
            let right = max(left, min(image.size.width, CGFloat(clipping.right)))
            let bottom = max(top, min(image.size.height, CGFloat(clipping.bottom)))
            rect = NSRect(x: left, y: image.size.height - bottom, width: right - left, height: bottom - top)
        } else {
            rect = bounds
        }
        guard !rect.isEmpty else { return rasterizedImage(size: NSSize(width: 1, height: 1)) {} }
        return rasterizedImage(size: rect.size) {
            image.draw(in: NSRect(origin: .zero, size: rect.size), from: rect, operation: .sourceOver,
                       fraction: CGFloat(min(255, max(0, alpha))) / 255)
        }
    }

    private func compositeBlendSourceAtop(
        base: NSImage,
        overlay: NSImage,
        x: Int,
        y: Int,
        operation: NSCompositingOperation
    ) -> NSImage? {
        guard let baseImage = ciImage(from: base),
              let overlayImage = ciImage(from: overlay)
        else { return nil }

        let translatedOverlay = overlayImage.transformed(by: CGAffineTransform(
            translationX: CGFloat(x),
            y: baseImage.extent.height - CGFloat(y) - overlayImage.extent.height
        ))
        let name: String
        switch operation {
        case .multiply: name = "CIMultiplyBlendMode"
        case .screen: name = "CIScreenBlendMode"
        case .overlay: name = "CIOverlayBlendMode"
        case .plusLighter: name = "CIAdditionCompositing"
        case .softLight: name = "CISoftLightBlendMode"
        case .hardLight: name = "CIHardLightBlendMode"
        case .colorDodge: name = "CIColorDodgeBlendMode"
        case .colorBurn: name = "CIColorBurnBlendMode"
        case .color: name = "CIColorBlendMode"
        case .luminosity: name = "CILuminosityBlendMode"
        case .hue: name = "CIHueBlendMode"
        case .saturation: name = "CISaturationBlendMode"
        case .darken: name = "CIDarkenBlendMode"
        case .lighten: name = "CILightenBlendMode"
        case .difference: name = "CIDifferenceBlendMode"
        case .exclusion: name = "CIExclusionBlendMode"
        default: return nil
        }
        guard let blend = CIFilter(name: name) else { return nil }
        blend.setValue(translatedOverlay, forKey: kCIInputImageKey)
        blend.setValue(baseImage, forKey: kCIInputBackgroundImageKey)
        guard let blended = blend.outputImage else { return nil }
        let clip = CIFilter.sourceAtopCompositing()
        clip.inputImage = blended
        clip.backgroundImage = baseImage
        guard let outputImage = clip.outputImage?.cropped(to: baseImage.extent),
              let output = Self.context.createCGImage(outputImage, from: baseImage.extent)
        else { return nil }
        return NSImage(cgImage: output, size: base.size)
    }

    func translated(_ image: NSImage, x: Int, y: Int) -> NSImage {
        if let animation = imageAnimation(from: image),
           let result = makeAnimatedImage(
               frames: animation.frames.map { translatedFrame($0, x: x, y: y) },
               durations: animation.durations,
               loopCount: animation.loopCount
           )
        {
            return result
        }
        return translatedFrame(image, x: x, y: y)
    }

    private func translatedFrame(_ image: NSImage, x: Int, y: Int) -> NSImage {
        rasterizedImage(size: image.size) {
            image.draw(
                in: NSRect(
                    x: CGFloat(x),
                    y: -CGFloat(y),
                    width: image.size.width,
                    height: image.size.height
                ),
                from: .zero,
                operation: .sourceOver,
                fraction: 1
            )
        }
    }

    private func rasterizedImage(size: NSSize, drawing: () -> Void) -> NSImage {
        let width = max(Int(size.width.rounded(.up)), 1)
        let height = max(Int(size.height.rounded(.up)), 1)
        guard let representation = makeBitmapRepresentation(width: width, height: height),
              let graphicsContext = NSGraphicsContext(bitmapImageRep: representation)
        else {
            return NSImage(size: size)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        graphicsContext.imageInterpolation = .none
        drawing()
        graphicsContext.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        representation.size = size
        let result = NSImage(size: size)
        result.addRepresentation(representation)
        return result
    }

    private func makeBitmapRepresentation(width: Int, height: Int) -> NSBitmapImageRep? {
        NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bitmapFormat: [],
            bytesPerRow: width * 4,
            bitsPerPixel: 32
        )
    }

    private func compositeSourceAtop(
        base: NSImage,
        overlay: NSImage,
        x: Int,
        y: Int
    ) -> NSImage? {
        guard let baseImage = ciImage(from: base),
              let overlayImage = ciImage(from: overlay)
        else { return nil }

        let translatedOverlay = overlayImage.transformed(by: CGAffineTransform(
            translationX: CGFloat(x),
            y: baseImage.extent.height - CGFloat(y) - overlayImage.extent.height
        ))
        let filter = CIFilter.sourceAtopCompositing()
        filter.inputImage = translatedOverlay
        filter.backgroundImage = baseImage
        guard let outputImage = filter.outputImage?.cropped(to: baseImage.extent),
              let output = Self.context.createCGImage(outputImage, from: baseImage.extent)
        else { return nil }
        return NSImage(cgImage: output, size: base.size)
    }

    private func ciImage(from image: NSImage) -> CIImage? {
        var proposedRect = NSRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(
            forProposedRect: &proposedRect,
            context: nil,
            hints: nil
        ) else { return nil }
        return CIImage(cgImage: cgImage)
    }

    func loadUsingTopLeftTransparency(_ url: URL) throws -> NSImage {
        try loadUsingTopLeftTransparency(url, data: checkedImageData(url))
    }

    private func loadUsingTopLeftTransparency(_ url: URL, data: Data) throws -> NSImage {
        if let rep = NSBitmapImageRep.imageReps(with: data).compactMap({ $0 as? NSBitmapImageRep }).first {
            let image = NSImage(size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
            image.addRepresentation(rep)
            return try applyingTopLeftTransparency(to: image, sourceURL: url)
        }
        guard let source = NSImage(data: data) else {
            throw SurfaceImageError.invalidImage(url)
        }
        return try applyingTopLeftTransparency(to: source, sourceURL: url)
    }

    func applyingTopLeftTransparency(
        to source: NSImage,
        sourceURL: URL = URL(filePath: "surface.png")
    ) throws -> NSImage {
        if let animation = imageAnimation(from: source) {
            let frames = try animation.frames.map {
                try applyingTopLeftTransparency(to: $0, sourceURL: sourceURL)
            }
            if let result = makeAnimatedImage(
                frames: frames,
                durations: animation.durations,
                loopCount: animation.loopCount
            ) {
                return result
            }
        }
        guard let sourceRepresentation = bestBitmapRepresentation(in: source)
            ?? source.cgImage(forProposedRect: nil, context: nil, hints: nil).map({ NSBitmapImageRep(cgImage: $0) })
        else {
            throw SurfaceImageError.invalidImage(sourceURL)
        }
        let pixelWidth = sourceRepresentation.pixelsWide
        let pixelHeight = sourceRepresentation.pixelsHigh
        let pixelSize = NSSize(width: pixelWidth, height: pixelHeight)

        guard let representation = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bitmapFormat: [],
            bytesPerRow: pixelWidth * 4,
            bitsPerPixel: 32
        ),
            let graphicsContext = NSGraphicsContext(bitmapImageRep: representation)
        else {
            throw SurfaceImageError.invalidImage(sourceURL)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        source.draw(in: NSRect(origin: .zero, size: pixelSize))
        graphicsContext.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        guard let pixels = representation.bitmapData else {
            throw SurfaceImageError.invalidImage(sourceURL)
        }
        let width = representation.pixelsWide
        let height = representation.pixelsHigh
        let bytesPerRow = representation.bytesPerRow
        let hasEmbeddedTransparency = (0 ..< height).contains { row in
            (0 ..< width).contains { column in
                pixels[row * bytesPerRow + column * 4 + 3] < 255
            }
        }
        if hasEmbeddedTransparency {
            representation.size = pixelSize
            let image = NSImage(size: pixelSize)
            image.addRepresentation(representation)
            return image
        }
        // NSBitmapImageRep uses y == 0 for the image's top row. The previous
        // implementation sampled the bottom-left pixel, which left YAYA's
        // bright-green marker visible for one animation frame.
        let keyOffset = 0
        let key = (pixels[keyOffset], pixels[keyOffset + 1], pixels[keyOffset + 2])

        for row in 0 ..< height {
            for column in 0 ..< width {
                let offset = row * bytesPerRow + column * 4
                if pixels[offset] == key.0,
                   pixels[offset + 1] == key.1,
                   pixels[offset + 2] == key.2
                {
                    // Avoid chroma-key color bleeding back in when AppKit
                    // interpolates small animation overlays.
                    pixels[offset] = 0
                    pixels[offset + 1] = 0
                    pixels[offset + 2] = 0
                    pixels[offset + 3] = 0
                }
            }
        }

        representation.size = pixelSize
        let image = NSImage(size: pixelSize)
        image.addRepresentation(representation)
        return image
    }

    func normalizedOverlapBounds(of image: NSImage) -> CGRect {
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard let source = bestBitmapRepresentation(in: image)
            ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(NSBitmapImageRep.init(cgImage:)),
            source.hasAlpha
        else { return full }
        let isRGBA = source.bitsPerSample == 8 && source.samplesPerPixel == 4
            && source.bitsPerPixel == 32 && !source.isPlanar && !source.bitmapFormat.contains(.alphaFirst)
        guard let bitmap = isRGBA ? source : rgbaBitmap(from: source), let bytes = bitmap.bitmapData else {
            return full
        }
        let width = bitmap.pixelsWide
        let height = bitmap.pixelsHigh
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1
        for y in 0 ..< height {
            let row = bytes.advanced(by: y * bitmap.bytesPerRow)
            for x in 0 ..< width where row[x * 4 + 3] != 0 {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = y
            }
        }
        let drawnWidth = maxX - minX + 1
        let drawnHeight = maxY - minY + 1
        // Small drawings use the full rendered canvas, including expanded animation layers.
        guard drawnWidth >= 50, drawnHeight >= 50 else { return full }
        return CGRect(
            x: CGFloat(minX) / CGFloat(width),
            y: CGFloat(height - maxY - 1) / CGFloat(height),
            width: CGFloat(drawnWidth) / CGFloat(width),
            height: CGFloat(drawnHeight) / CGFloat(height)
        )
    }

    private func bestBitmapRepresentation(in image: NSImage) -> NSBitmapImageRep? {
        image.representations.compactMap { $0 as? NSBitmapImageRep }.max { lhs, rhs in
            let lhsFrames = lhs.value(forProperty: .frameCount) as? Int ?? 1
            let rhsFrames = rhs.value(forProperty: .frameCount) as? Int ?? 1
            if (lhsFrames > 1) != (rhsFrames > 1) {
                return lhsFrames <= 1
            }
            return lhs.pixelsWide * lhs.pixelsHigh < rhs.pixelsWide * rhs.pixelsHigh
        }
    }

    private func applyingAlphaMask(source: NSImage, mask: NSImage, sourceURL: URL) throws -> NSImage {
        if let animation = imageAnimation(from: source) {
            let frames = try animation.frames.map {
                try applyingAlphaMask(source: $0, mask: mask, sourceURL: sourceURL)
            }
            if let result = makeAnimatedImage(
                frames: frames,
                durations: animation.durations,
                loopCount: animation.loopCount
            ) {
                return result
            }
        }
        guard let sourceRepresentation = bestBitmapRepresentation(in: source)
            ?? source.cgImage(forProposedRect: nil, context: nil, hints: nil).map({ NSBitmapImageRep(cgImage: $0) }),
            let maskRepresentation = bestBitmapRepresentation(in: mask)
            ?? mask.cgImage(forProposedRect: nil, context: nil, hints: nil).map({ NSBitmapImageRep(cgImage: $0) })
        else {
            throw SurfaceImageError.invalidImage(sourceURL)
        }
        let width = sourceRepresentation.pixelsWide
        let height = sourceRepresentation.pixelsHigh
        // Normalize both images once. colorAt/setColor in the pixel loop makes
        // ordinary PNA-backed surface changes take hundreds of milliseconds.
        guard let sourcePixels = rgbaBitmap(from: sourceRepresentation),
              let maskPixels = rgbaBitmap(from: maskRepresentation)
        else {
            throw SurfaceImageError.compositionFailed(sourceURL)
        }
        guard let output = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bitmapFormat: [],
            bytesPerRow: width * 4,
            bitsPerPixel: 32
        )
        else {
            throw SurfaceImageError.compositionFailed(sourceURL)
        }

        guard let sourceData = sourcePixels.bitmapData,
              let maskData = maskPixels.bitmapData,
              let outputData = output.bitmapData
        else { throw SurfaceImageError.compositionFailed(sourceURL) }
        for y in 0 ..< height {
            for x in 0 ..< width {
                let sourceOffset = y * sourcePixels.bytesPerRow + x * 4
                let outputOffset = y * output.bytesPerRow + x * 4
                // PNA masks can be larger or smaller. Align their top-left
                // corners and treat pixels outside the mask as transparent.
                var maskRed = 0
                if x < maskPixels.pixelsWide, y < maskPixels.pixelsHigh {
                    let offset = y * maskPixels.bytesPerRow + x * 4
                    let alpha = Int(maskData[offset + 3])
                    // Bitmap contexts hold premultiplied RGB. PNA uses the
                    // original red channel independently of mask alpha.
                    if alpha != 0 {
                        maskRed = min(255, (Int(maskData[offset]) * 255 + alpha / 2) / alpha)
                    }
                }
                for channel in 0 ..< 3 {
                    outputData[outputOffset + channel] = UInt8(
                        (Int(sourceData[sourceOffset + channel]) * maskRed + 127) / 255
                    )
                }
                outputData[outputOffset + 3] = UInt8(
                    (Int(sourceData[sourceOffset + 3]) * maskRed + 127) / 255
                )
            }
        }
        output.size = NSSize(width: width, height: height)
        let result = NSImage(size: output.size)
        result.addRepresentation(output)
        return result
    }

    private func rgbaBitmap(from source: NSBitmapImageRep) -> NSBitmapImageRep? {
        let size = NSSize(width: source.pixelsWide, height: source.pixelsHigh)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: source.pixelsWide,
            pixelsHigh: source.pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bitmapFormat: [],
            bytesPerRow: source.pixelsWide * 4,
            bitsPerPixel: 32
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        source.draw(in: NSRect(origin: .zero, size: size))
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }

    private func compositeAnimated(
        base: NSImage,
        overlay: NSImage,
        x: Int,
        y: Int,
        operation: NSCompositingOperation,
        clipsToBaseAlpha: Bool
    ) -> NSImage? {
        let baseAnimation = imageAnimation(from: base)
        let overlayAnimation = imageAnimation(from: overlay)
        let frames: [NSImage]
        let durations: [TimeInterval]
        let loopCount: Int

        switch (baseAnimation, overlayAnimation) {
        case let (baseAnimation?, nil):
            frames = baseAnimation.frames.map {
                compositeFrame(
                    base: $0,
                    overlay: overlay,
                    x: x,
                    y: y,
                    operation: operation,
                    clipsToBaseAlpha: clipsToBaseAlpha
                )
            }
            durations = baseAnimation.durations
            loopCount = baseAnimation.loopCount
        case let (nil, overlayAnimation?):
            frames = overlayAnimation.frames.map {
                compositeFrame(
                    base: base,
                    overlay: $0,
                    x: x,
                    y: y,
                    operation: operation,
                    clipsToBaseAlpha: clipsToBaseAlpha
                )
            }
            durations = overlayAnimation.durations
            loopCount = overlayAnimation.loopCount
        case let (baseAnimation?, overlayAnimation?) where baseAnimation.hasSameTimeline(as: overlayAnimation):
            frames = zip(baseAnimation.frames, overlayAnimation.frames).map { baseFrame, overlayFrame in
                compositeFrame(
                    base: baseFrame,
                    overlay: overlayFrame,
                    x: x,
                    y: y,
                    operation: operation,
                    clipsToBaseAlpha: clipsToBaseAlpha
                )
            }
            durations = baseAnimation.durations
            loopCount = combinedLoopCount(baseAnimation.loopCount, overlayAnimation.loopCount)
        case let (baseAnimation?, overlayAnimation?):
            guard let merged = mergedTimeline(baseAnimation, overlayAnimation) else { return nil }
            frames = merged.map { sample in
                compositeFrame(
                    base: baseAnimation.frames[sample.baseFrame],
                    overlay: overlayAnimation.frames[sample.overlayFrame],
                    x: x,
                    y: y,
                    operation: operation,
                    clipsToBaseAlpha: clipsToBaseAlpha
                )
            }
            durations = merged.map(\.duration)
            loopCount = combinedLoopCount(baseAnimation.loopCount, overlayAnimation.loopCount)
        default:
            return nil
        }

        return makeAnimatedImage(frames: frames, durations: durations, loopCount: loopCount)
    }

    private func mergedTimeline(
        _ base: SurfaceImageAnimation,
        _ overlay: SurfaceImageAnimation
    ) -> [(baseFrame: Int, overlayFrame: Int, duration: TimeInterval)]? {
        let baseDurations = base.durations.map(Self.durationMilliseconds)
        let overlayDurations = overlay.durations.map(Self.durationMilliseconds)
        let baseCycle = baseDurations.reduce(0, +)
        let overlayCycle = overlayDurations.reduce(0, +)
        guard baseCycle > 0, overlayCycle > 0 else { return nil }
        let divisor = greatestCommonDivisor(baseCycle, overlayCycle)
        guard baseCycle / divisor <= 120_000 / overlayCycle else { return nil }
        let duration = baseCycle / divisor * overlayCycle
        guard duration <= 120_000 else { return nil }

        var boundaries: Set<Int> = [0, duration]
        addBoundaries(for: baseDurations, through: duration, to: &boundaries)
        addBoundaries(for: overlayDurations, through: duration, to: &boundaries)
        let ordered = boundaries.sorted()
        guard ordered.count <= 10001 else { return nil }
        return zip(ordered, ordered.dropFirst()).map { start, end in
            (
                baseFrame: frameIndex(at: start, durations: baseDurations),
                overlayFrame: frameIndex(at: start, durations: overlayDurations),
                duration: TimeInterval(end - start) / 1000
            )
        }
    }

    private static func durationMilliseconds(_ duration: TimeInterval) -> Int {
        max(Int((duration * 1000).rounded()), 10)
    }

    private func addBoundaries(for durations: [Int], through end: Int, to boundaries: inout Set<Int>) {
        let cycle = durations.reduce(0, +)
        var cycleStart = 0
        while cycleStart < end {
            var boundary = cycleStart
            for duration in durations {
                boundary += duration
                if boundary < end {
                    boundaries.insert(boundary)
                }
            }
            cycleStart += cycle
        }
    }

    private func frameIndex(at time: Int, durations: [Int]) -> Int {
        let cycle = durations.reduce(0, +)
        let offset = time % cycle
        var boundary = 0
        for (index, duration) in durations.enumerated() {
            boundary += duration
            if offset < boundary {
                return index
            }
        }
        return max(durations.count - 1, 0)
    }

    private func greatestCommonDivisor(_ lhs: Int, _ rhs: Int) -> Int {
        var a = lhs
        var b = rhs
        while b != 0 {
            (a, b) = (b, a % b)
        }
        return max(a, 1)
    }

    private func combinedLoopCount(_ lhs: Int, _ rhs: Int) -> Int {
        if lhs == 0 {
            return rhs
        }
        if rhs == 0 {
            return lhs
        }
        return min(lhs, rhs)
    }

    private func imageAnimation(from image: NSImage) -> SurfaceImageAnimation? {
        guard let representation = bestBitmapRepresentation(in: image),
              let frameCount = representation.value(forProperty: .frameCount) as? Int,
              frameCount > 1
        else { return nil }
        let currentFrame = representation.value(forProperty: .currentFrame) as? Int ?? 0
        defer { representation.setProperty(.currentFrame, withValue: currentFrame) }

        var frames: [NSImage] = []
        var durations: [TimeInterval] = []
        for index in 0 ..< frameCount {
            representation.setProperty(.currentFrame, withValue: index)
            guard let frame = representation.cgImage else { return nil }
            let size = NSSize(width: frame.width, height: frame.height)
            frames.append(NSImage(cgImage: frame, size: size))
            let duration = (representation.value(forProperty: .currentFrameDuration) as? NSNumber)?
                .doubleValue ?? 0.1
            durations.append(max(duration, 0.01))
        }
        let loopCount = (representation.value(forProperty: .loopCount) as? NSNumber)?.intValue ?? 0
        return SurfaceImageAnimation(frames: frames, durations: durations, loopCount: loopCount)
    }

    private func makeAnimatedImage(
        frames: [NSImage],
        durations: [TimeInterval],
        loopCount: Int
    ) -> NSImage? {
        guard frames.count > 1, frames.count == durations.count else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            "public.png" as CFString,
            frames.count,
            nil
        ) else { return nil }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyPNGDictionary: [
                kCGImagePropertyAPNGLoopCount: loopCount
            ]
        ] as CFDictionary)
        for (frame, duration) in zip(frames, durations) {
            guard let image = frame.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                return nil
            }
            CGImageDestinationAddImage(destination, image, [
                kCGImagePropertyPNGDictionary: [
                    kCGImagePropertyAPNGDelayTime: duration,
                    kCGImagePropertyAPNGUnclampedDelayTime: duration
                ]
            ] as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination),
              let decoded = NSImage(data: data as Data),
              let representation = bestBitmapRepresentation(in: decoded)
        else { return nil }
        let size = frames[0].size
        representation.size = size
        let result = NSImage(size: size)
        result.addRepresentation(representation)
        return result
    }
}

private struct SurfaceImageAnimation {
    let frames: [NSImage]
    let durations: [TimeInterval]
    let loopCount: Int

    func hasSameTimeline(as other: SurfaceImageAnimation) -> Bool {
        guard frames.count == other.frames.count,
              durations.count == other.durations.count
        else { return false }
        return zip(durations, other.durations).allSatisfy { abs($0 - $1) < 0.001 }
    }
}

enum SurfaceImageError: LocalizedError {
    case invalidImage(URL)
    case compositionFailed(URL)

    var errorDescription: String? {
        switch self {
        case let .invalidImage(url):
            "画像を読み込めない: \(url.path)"
        case let .compositionFailed(url):
            "Surfaceを合成できない: \(url.path)"
        }
    }
}
