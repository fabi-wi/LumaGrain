import CoreImage
import Foundation
import ImageIO

@main
struct Checks {
    static func main() throws {
        let lab = Lab.shared
        let src = URL(fileURLWithPath: ".build/Calibration.png")
        let frame = try Frame(Data(contentsOf: src), name: src.lastPathComponent)
        let tmp = URL(fileURLWithPath: ".build")
        let image = frame.preview(maxSide: 900)
        var recipe = Recipe()
        let start = Date()
        for stock in Stock.allCases {
            recipe.stock = stock
            let scan = try lab.render(image, recipe)
            let name = stock.rawValue.split(separator: " ")[0]
            try lab.write(scan.image, format: .jpg, to: tmp.appendingPathComponent("\(name).jpg"))
            print(name, scan.engine, scan.image.width, scan.image.height, scan.image.bitsPerComponent)
            precondition(
                scan.image.width == 900 && scan.image.height == 600 && scan.image.bitsPerComponent == 16)
        }
        print("3 previews", Date().timeIntervalSince(start))
        recipe.stock = .ember
        let full = try lab.render(frame.image, recipe)
        for format in Format.allCases {
            let url = tmp.appendingPathComponent("Full." + format.ext)
            try lab.write(full.image, format: format, to: url)
            let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
            let loaded = CGImageSourceCreateImageAtIndex(source, 0, nil)!
            precondition(loaded.width == frame.width && loaded.height == frame.height)
            precondition(loaded.bitsPerComponent == (format == .jpg ? 8 : 16))
        }
        let probe = try lab.inspect(image, recipe, at: CGPoint(x: 0.51, y: 0.35))
        print("Probe", probe.x, probe.y, probe.sample)
        let again = try lab.inspect(image, recipe, at: CGPoint(x: 0.51, y: 0.35))
        precondition(probe.sample.gMask == again.sample.gMask)
        func bytes(_ r: Recipe, negative: Bool = false) throws -> Data {
            let scan = try lab.render(frame.preview(maxSide: 300), r, negative: negative)
            return scan.image.dataProvider!.data! as Data
        }
        let probeCounts = [probe.sample.redCount, probe.sample.greenCount, probe.sample.blueCount]
        for layer in 0..<3 {
            let sites = probe.crystals.filter { Int($0.layer) == layer }
            precondition(sites.count == probe.count)
            precondition(sites.allSatisfy { $0.z >= Float(layer * 4) && $0.z <= Float(layer * 4 + 3) })
            precondition(sites.filter { $0.active > 0 }.count == Int(probeCounts[layer]))
        }
        let projected = recipe.settings(2688, 4032, full: true)
        precondition(projected.samples == 452)
        let gate = frame.negativeInput(true)
        precondition(gate.width * 2 == gate.height * 3)
        let first = try bytes(recipe)
        var chemistry = recipe
        chemistry.development = 0.7
        let shorter = try bytes(chemistry)
        precondition(shorter != first)
        chemistry = recipe
        chemistry.printEV = 0.65
        let changedPrint = try bytes(chemistry)
        let originalNegative = try bytes(recipe, negative: true)
        let changedNegative = try bytes(chemistry, negative: true)
        precondition(changedPrint != first && originalNegative == changedNegative)
        let second = try bytes(recipe)
        precondition(first == second)
        recipe.seed += 1
        let different = try bytes(recipe)
        precondition(first != different)
        recipe.grain = 0
        let noGrain = try bytes(recipe)
        recipe.seed += 1
        let repeatNoGrain = try bytes(recipe)
        precondition(repeatNoGrain == noGrain)
        recipe.halation = 0
        let noHalo = try bytes(recipe)
        precondition(noHalo != noGrain)
        let negative = try bytes(recipe, negative: true)
        precondition(negative != noHalo)
        do {
            _ = try Frame(Data([0, 1, 2]), name: "corrupt.jpg")
            fatalError("Invalid data accepted")
        } catch FilmError.input {}
        print("Checks passed")
    }
}
