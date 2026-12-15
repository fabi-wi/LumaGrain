import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

enum Stock: String, CaseIterable, Identifiable {
    case ember = "Ember 640"
    case cobalt = "Cobalt 400"
    case silver = "Silver 100"
    var id: Self { self }
    var tag: String {
        switch self {
        case .ember: return "Tungsten · red halation"
        case .cobalt: return "Inverted · blue halation"
        case .silver: return "Panchromatic · fine grain"
        }
    }
}

struct Recipe: Equatable {
    var stock: Stock = .ember
    var gate35 = false
    var exposure = 0.0, warmth = 0.0, contrast = 1.04, saturation = 1.0
    var halation = 0.85, radius = 1.0, grain = 0.72, size = 1.0, fade = 0.025, vignette = 0.14
    var development = 1.0, softness = 1.0, printEV = 0.0
    var seed: UInt32 = 24701

    func settings(_ width: Int, _ height: Int, negative: Bool = false, full: Bool = false) -> LGSettings {
        // Fit an uncropped field into a 36 × 24 mm gate.
        let long = Double(max(width, height))
        let pitch = min(36000 / long, 24000 / Double(min(width, height)))
        let sites = 5.67 * pitch * pitch / (size * size)
        let samples = full ? max(12, min(4096, sites.rounded())) : min(84, max(12, sites.rounded()))
        let scale = min(1.5, max(0.20, long / 4032))
        let spread = min(0.275, 0.060 * scale * scale * softness * size)
        let amp = grain * (stock == .silver ? 0.42 : 1.0) * min(1.6, sqrt(size))
        let magnitude = amp * 0.314 * sqrt(samples) * pow(scale, 0.67) * (1 + 2.4 * spread)
        return LGSettings(
            width: UInt32(width), rows: UInt32(height), yOffset: 0,
            stock: stock == .ember ? 0 : stock == .cobalt ? 1 : 2, seed: seed, negative: negative ? 1 : 0,
            exposure: Float(exp2(exposure)), warmth: Float(warmth), contrast: Float(contrast),
            saturation: Float(saturation),
            scatter: Float(halation * (stock == .silver ? 0.24 : 0.90)), grain: Float(magnitude),
            pitch: Float(pitch),
            fade: Float(fade), vignette: Float(vignette), height: Float(height), samples: UInt32(samples),
            time: Float(development), diffusion: Float(spread), scanEV: Float(exp2(printEV)))
    }
}

enum Format: String, CaseIterable, Identifiable {
    case jpg = "JPEG"
    case png = "PNG · 16 bit"
    case tiff = "TIFF · 16 bit"
    var id: Self { self }
    var type: UTType { self == .jpg ? .jpeg : self == .png ? .png : .tiff }
    var ext: String { self == .jpg ? "jpg" : self == .png ? "png" : "tiff" }
}

enum FilmError: String, LocalizedError {
    case input = "This image could not be decoded. Try a supported RAW, JPEG, HEIC, PNG or TIFF."
    case output = "The image could not be saved. Check the destination and available disk space."
    case limit = "This image is too large to process on this device."
    case render = "Could not allocate memory for the film scan."
    var errorDescription: String? { rawValue }
}

struct Frame {
    let image: CGImage
    let name: String
    let raw: Bool
    var width: Int { image.width }
    var height: Int { image.height }
    var dimensions: String { "\(width) × \(height)" }

    init(_ data: Data, name: String) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let w = props[kCGImagePropertyPixelWidth] as? Int,
            let h = props[kCGImagePropertyPixelHeight] as? Int,
            w > 0, h > 0
        else { throw FilmError.input }
        guard w <= 65535, h <= 65535, w * h <= 180_000_000 else { throw FilmError.limit }
        let ext = (name as NSString).pathExtension.lowercased()
        let uti = CGImageSourceGetType(source) as String?
        let isRaw =
            uti.flatMap { UTType($0) }?.conforms(to: .rawImage) == true
            || ["raw", "dng", "arw", "cr2", "cr3", "raf", "rw2", "nef", "orf", "pef"].contains(ext)
        if isRaw {
            guard let filter = CIRAWFilter(imageData: data, identifierHint: uti) else {
                throw FilmError.input
            }
            filter.boostAmount = 0
            filter.localToneMapAmount = 0
            // Offset for a linear iPhone DNG decoded with the usual tone boost disabled.
            let exif = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            if (exif?[kCGImagePropertyTIFFModel] as? String)?.contains("iPhone") == true {
                filter.exposure += 0.89
            }
            guard let rawImage = filter.outputImage,
                rawImage.extent.width * rawImage.extent.height <= 180_000_000,
                let decoded = CIContext().createCGImage(
                    rawImage, from: rawImage.extent, format: .RGBAh,
                    colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
            else { throw FilmError.input }
            image = decoded
        } else {
            let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
            var decoded: CGImage?
            if orientation == 1 {
                decoded = CGImageSourceCreateImageAtIndex(
                    source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            } else {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(w, h),
                    kCGImageSourceCreateThumbnailWithTransform: true,
                ]
                decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }
            guard let decoded else { throw FilmError.input }
            image = decoded
        }
        self.name = name
        raw = isRaw
    }

    func negativeInput(_ gate: Bool) -> CGImage {
        guard gate else { return image }
        let landscape = width >= height
        let unit = min(max(width, height) / 3, min(width, height) / 2)
        guard unit >= 1 else { return image }
        let w = landscape ? unit * 3 : unit * 2
        let h = landscape ? unit * 2 : unit * 3
        let rect = CGRect(x: (width - w) / 2, y: (height - h) / 2, width: w, height: h)
        guard let crop = image.cropping(to: rect) else { return image }
        return Self.resample(crop, maxSide: 4032)
    }
    func preview(maxSide: Int) -> CGImage { Self.resample(image, maxSide: maxSide) }
    static func resample(_ image: CGImage, maxSide: Int) -> CGImage {
        let width = image.width
        let height = image.height
        let factor = min(1.0, Double(maxSide) / Double(max(width, height)))
        guard factor < 1 else { return image }
        let w = max(1, Int((Double(width) * factor).rounded()))
        let h = max(1, Int((Double(height) * factor).rounded()))
        // A display-referred thumbnail would clip RAW highlights before diffusion.
        let flags =
            CGBitmapInfo.byteOrder16Little.rawValue | CGBitmapInfo.floatComponents.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        if let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 16, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, bitmapInfo: flags)
        {
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            if let preview = ctx.makeImage() { return preview }
        }
        return (try? raster(image, width: w, height: h, bits: 16)) ?? image
    }
}

private func raster(_ image: CGImage, width: Int, height: Int, bits: Int) throws -> CGImage {
    let order: CGBitmapInfo = bits == 16 ? .byteOrder16Little : .byteOrder32Big
    guard
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: bits, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: order.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw FilmError.render }
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let result = ctx.makeImage() else { throw FilmError.render }
    return result
}

// Runtime compilation keeps the CPU and Metal paths on the same source.
final class Accelerator {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLComputePipelineState
    let scanner: MTLComputePipelineState

    init?(device: MTLDevice) {
        guard let path = Bundle.main.url(forResource: "Emulsion", withExtension: "h"),
            let code = try? String(contentsOf: path, encoding: .utf8),
            let queue = device.makeCommandQueue()
        else { return nil }
        do {
            let library = try device.makeLibrary(source: code, options: nil)
            guard let kernel = library.makeFunction(name: "film") else { return nil }
            pipeline = try device.makeComputePipelineState(function: kernel)
            guard let scan = library.makeFunction(name: "scanFilm") else { return nil }
            scanner = try device.makeComputePipelineState(function: scan)
            self.device = device
            self.queue = queue
        } catch {
            NSLog("LumaGrain CPU fallback: %@", error.localizedDescription)
            return nil
        }
    }

    func process(
        _ pixels: UnsafeRawPointer, _ light: UnsafeRawPointer, _ output: UnsafeMutableRawPointer,
        _ settings: LGSettings
    ) -> Bool {
        var s = settings
        let count = Int(s.rows) * Int(s.width)
        guard let a = device.makeBuffer(bytes: pixels, length: 16 * count, options: .storageModeShared),
            let b = device.makeBuffer(bytes: light, length: 4 * count, options: .storageModeShared),
            let c = device.makeBuffer(length: 16 * count, options: .storageModePrivate),
            let d = device.makeBuffer(length: 8 * count, options: .storageModeShared),
            let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder()
        else { return false }
        encoder.setComputePipelineState(pipeline)
        for (index, buffer) in [a, b, c].enumerated() { encoder.setBuffer(buffer, offset: 0, index: index) }
        encoder.setBytes(&s, length: MemoryLayout<LGSettings>.stride, index: 3)
        let lanes = pipeline.threadExecutionWidth
        let rows = min(8, pipeline.maxTotalThreadsPerThreadgroup / lanes)
        encoder.dispatchThreadgroups(
            MTLSize(
                width: (Int(s.width) + lanes - 1) / lanes, height: (Int(s.rows) + rows - 1) / rows, depth: 1),
            threadsPerThreadgroup: MTLSize(width: lanes, height: rows, depth: 1))
        encoder.endEncoding()
        guard let scan = command.makeComputeCommandEncoder() else { return false }
        scan.setComputePipelineState(scanner)
        scan.setBuffer(c, offset: 0, index: 0)
        scan.setBuffer(d, offset: 0, index: 1)
        scan.setBytes(&s, length: MemoryLayout<LGSettings>.stride, index: 2)
        let n = scanner.threadExecutionWidth
        let m = min(8, scanner.maxTotalThreadsPerThreadgroup / n)
        scan.dispatchThreadgroups(
            MTLSize(width: (Int(s.width) + n - 1) / n, height: (Int(s.rows) + m - 1) / m, depth: 1),
            threadsPerThreadgroup: MTLSize(width: n, height: m, depth: 1))
        scan.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { return false }
        memcpy(output, d.contents(), count * 8)
        return true
    }
}

struct Inspection {
    let sample: LGSample
    let crystals: [LGCrystal]
    let count: Int
    let x: Int
    let y: Int
}
struct Scan {
    let image: CGImage
    let engine: String
}

final class Lab: @unchecked Sendable {
    static let shared = Lab()
    private let accelerator: Accelerator?
    private let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
    private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    init(cpu: Bool = false) {
        accelerator = cpu ? nil : MTLCreateSystemDefaultDevice().flatMap { Accelerator(device: $0) }
    }

    private func read(_ image: CGImage, _ w: Int, _ h: Int, _ pixels: UnsafeMutablePointer<Float>) throws {
        let flags =
            CGBitmapInfo.byteOrder32Little.rawValue | CGBitmapInfo.floatComponents.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        guard
            let ctx = CGContext(
                data: pixels, width: w, height: h, bitsPerComponent: 32, bytesPerRow: w * 16,
                space: linear, bitmapInfo: flags)
        else { throw FilmError.render }
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }

    struct Glow {
        var light: [Float]
        let width, height: Int
    }
    // A two-scale return path for light transmitted through the emulsion.
    private func scatter(_ image: CGImage, _ recipe: Recipe) throws -> Glow {
        let factor = min(1.0, 2048.0 / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * factor))
        let h = max(1, Int(Double(image.height) * factor))
        let pixels = UnsafeMutablePointer<Float>.allocate(capacity: w * h * 4)
        defer { pixels.deallocate() }
        try read(image, w, h, pixels)
        var light = [Float](repeating: 0, count: w * h)
        for i in 0..<w * h {
            let peak = min(5, max(0, pixels[i * 4], pixels[i * 4 + 1], pixels[i * 4 + 2]))
            let energy = max(0, peak - 0.68)
            light[i] = min(3, energy * (0.82 + 0.58 * energy))
        }
        lgBlur(&light, Int32(w), Int32(h), Float(Double(max(w, h)) * recipe.radius * 0.0125))
        return Glow(light: light, width: w, height: h)
    }

    func inspect(_ image: CGImage, _ recipe: Recipe, at point: CGPoint, full: Bool = false) throws
        -> Inspection
    {
        let w = image.width
        let h = image.height
        let x = min(w - 1, max(0, Int(point.x * Double(w))))
        let y = min(h - 1, max(0, Int(point.y * Double(h))))
        var pixels = [Float](repeating: 0, count: 4)
        var light = [Float](repeating: 0, count: w)
        guard let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else {
            throw FilmError.render
        }
        try read(pixel, 1, 1, &pixels)
        let glow = try scatter(image, recipe)
        lgUpsample(glow.light, Int32(glow.width), Int32(glow.height), &light, Int32(w), Int32(h), Int32(y), 1)
        let settings = recipe.settings(w, h, full: full)
        let n = Int(settings.samples)
        var sites = [LGCrystal](repeating: LGCrystal(), count: n * 3)
        let sample = lgInspect(pixels, light[x], UInt32(x), UInt32(y), settings, &sites)
        return Inspection(sample: sample, crystals: sites, count: n, x: x, y: y)
    }

    func render(
        _ image: CGImage, _ recipe: Recipe, negative: Bool = false, full: Bool = false,
        progress: (Double) -> Void = { _ in }
    ) throws -> Scan {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0 else { throw FilmError.input }
        let strip = min(h, max(12, min(384, 950_000 / w)))
        var s = recipe.settings(w, h, negative: negative, full: full)
        let glow = recipe.halation > 0 ? try scatter(image, recipe) : nil
        let pixels = UnsafeMutablePointer<Float>.allocate(capacity: (strip + 2) * w * 4)
        let light = UnsafeMutablePointer<Float>.allocate(capacity: (strip + 2) * w)
        let tile = UnsafeMutablePointer<UInt16>.allocate(capacity: (strip + 2) * w * 4)
        defer {
            tile.deallocate()
            pixels.deallocate()
            light.deallocate()
        }
        guard let mem = malloc(w * h * 8) else { throw FilmError.render }
        var allGPU = true
        do {
            for row in stride(from: 0, to: h, by: strip) {
                try Task.checkCancellation()
                // Neighbouring strips share their outer row, so dye clouds
                // cross strip boundaries without a visible seam.
                let visible = min(strip, h - row)
                let first = max(0, row - 1)
                let rows = min(h, row + visible + 1) - first
                s.rows = UInt32(rows)
                s.yOffset = UInt32(first)
                let out = mem.advanced(by: row * w * 8).assumingMemoryBound(to: UInt16.self)
                try autoreleasepool {
                    guard let region = image.cropping(to: CGRect(x: 0, y: first, width: w, height: rows))
                    else {
                        throw FilmError.render
                    }
                    try read(region, w, rows, pixels)
                    if let glow {
                        lgUpsample(
                            glow.light, Int32(glow.width), Int32(glow.height), light, Int32(w), Int32(h),
                            Int32(first), Int32(rows))
                    } else {
                        memset(light, 0, w * rows * 4)
                    }
                    if accelerator?.process(pixels, light, tile, s) != true {
                        allGPU = false
                        lgRender(pixels, light, tile, s)
                    }
                }
                memcpy(out, tile.advanced(by: (row - first) * w * 4), visible * w * 8)
                progress(Double(row + visible) / Double(h))
            }
        } catch {
            free(mem)
            throw error
        }
        let data = Data(bytesNoCopy: mem, count: w * h * 8, deallocator: .free)
        let flags = CGBitmapInfo(
            rawValue: CGBitmapInfo.byteOrder16Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data: data as CFData),
            let cg = CGImage(
                width: w, height: h, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: w * 8,
                space: srgb, bitmapInfo: flags, provider: provider, decode: nil, shouldInterpolate: true,
                intent: .defaultIntent)
        else { throw FilmError.render }
        return Scan(image: cg, engine: allGPU ? "Metal" : "Multicore CPU")
    }

    func write(_ scan: CGImage, format: Format, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        let temp = dir.appendingPathComponent(".lumagrain-" + UUID().uuidString + "." + format.ext)
        defer { try? FileManager.default.removeItem(at: temp) }
        let target = format == .jpg ? try raster(scan, width: scan.width, height: scan.height, bits: 8) : scan
        guard
            let destination = CGImageDestinationCreateWithURL(
                temp as CFURL, format.type.identifier as CFString, 1, nil)
        else { throw FilmError.output }
        let settings: [CFString: Any] =
            format == .jpg ? [kCGImageDestinationLossyCompressionQuality: 0.97] : [:]
        CGImageDestinationAddImage(destination, target, settings as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FilmError.output }
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: url)
        }
    }
}
