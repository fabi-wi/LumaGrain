import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Mode: String, CaseIterable {
    case scan = "Scan"
    case split = "Compare"
    case negative = "Negative"
    case probe = "Microscope"
    var symbol: String {
        switch self {
        case .scan: return "photo"
        case .split: return "rectangle.split.2x1"
        case .negative: return "circle.lefthalf.filled"
        case .probe: return "magnifyingglass"
        }
    }
}

@MainActor
final class Studio: ObservableObject {
    @Published var frame: Frame?
    @Published var original: CGImage?
    @Published var result: CGImage?
    @Published var stocks: [Stock: CGImage] = [:]
    @Published var recipe = Recipe() {
        didSet {
            if recipe != oldValue {
                if !restoring { remember(oldValue) }
                request()
            }
        }
    }
    @Published var mode = Mode.scan {
        didSet {
            if (oldValue == .negative) != (mode == .negative) { request() }
            if mode == .probe { inspect() }
        }
    }
    @Published var point = CGPoint(x: 0.37, y: 0.57)
    @Published var probe: Inspection?
    @Published var format = Format.jpg
    @Published var progress: Double?
    @Published var exportText = "Rendering"
    @Published var batchFolder: URL?
    @Published var batchSummary: String?
    private var initialRecipe = Recipe()
    @Published var error: String?
    @Published var status = "Preparing preview"
    @Published var loading = false
    @Published var processing = false
    @Published var lastFile: URL?
    @Published var roll = [URL]()
    @Published var position = 0
    @Published var history = [Recipe]()
    @Published var future = [Recipe]()
    @Published var hist = [Double]()
    @Published var fullPreview = false { didSet { if oldValue != fullPreview { request() } } }
    private var restoring = false
    private var lastEdit = Date.distantPast
    private var previewTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var probeTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    private var edits = [URL: Recipe]()
    private var currentURL: URL?
    private var viewID = UUID()
    private var loadID = UUID()
    private var probeID = UUID()

    var busy: Bool { loading || progress != nil }
    @Published private var gateSource: CGImage?
    @Published private var gatePreview: CGImage?
    var source: CGImage? {
        if recipe.gate35 { return fullPreview ? gateSource : gatePreview }
        return fullPreview ? frame?.image : original
    }
    var outputSize: String {
        if recipe.gate35, let scan = gateSource { return "\(scan.width) × \(scan.height)" }
        return frame?.dimensions ?? "Full size"
    }
    var canSave: Bool { frame != nil && !busy }
    var isDemo: Bool { currentURL == Bundle.main.url(forResource: "Calibration", withExtension: "png") }
    private func remember(_ old: Recipe) {
        if Date().timeIntervalSince(lastEdit) > 0.32 || history.isEmpty || old.stock != recipe.stock
            || old.seed != recipe.seed
        {
            if history.count > 70 { history.removeFirst() }
            history.append(old)
        }
        future.removeAll()
        lastEdit = Date()
    }
    func reset() {
        lastEdit = .distantPast
        recipe = Recipe()
    }
    func undo() {
        guard let edit = history.popLast() else { return }
        future.append(recipe)
        restore(edit)
    }
    func redo() {
        guard let edit = future.popLast() else { return }
        history.append(recipe)
        restore(edit)
    }
    private func restore(_ value: Recipe) {
        restoring = true
        recipe = value
        restoring = false
        lastEdit = .distantPast
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .rawImage]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Choose one or more photographs"
        if panel.runModal() == .OK { open(panel.urls) }
    }
    func demo() {
        if let url = Bundle.main.url(forResource: "Calibration", withExtension: "png") { open([url]) }
    }
    func open(_ urls: [URL]) {
        guard !urls.isEmpty, progress == nil else { return }
        initialRecipe = recipe
        roll = urls
        edits.removeAll()
        load(0, rememberCurrent: false)
    }
    func load(_ index: Int, rememberCurrent: Bool = true) {
        guard roll.indices.contains(index), progress == nil else { return }
        if rememberCurrent, let currentURL { edits[currentURL] = recipe }
        let url = roll[index]
        position = index
        loading = true
        lastFile = nil
        loadTask?.cancel()
        previewTask?.cancel()
        loadID = UUID()
        let id = loadID
        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                let frame = try Frame(data, name: url.lastPathComponent)
                try Task.checkCancellation()
                let preview = frame.preview(maxSide: 2000)
                let gate = frame.negativeInput(true)
                let proof = Frame.resample(gate, maxSide: 2000)
                let tiny = frame.preview(maxSide: 242)
                var looks = [Stock: CGImage]()
                for stock in Stock.allCases {
                    try Task.checkCancellation()
                    looks[stock] = try Lab.shared.render(tiny, Recipe(stock: stock)).image
                }
                await self?.loaded(frame, preview, looks, url, id, gate, proof)
            } catch is CancellationError {} catch {
                await self?.loadFailed(error.localizedDescription, id)
            }
        }
    }
    private func loadFailed(_ message: String, _ id: UUID) {
        guard id == loadID else { return }
        loading = false
        error = message
        if let currentURL, let idx = roll.firstIndex(of: currentURL) { position = idx }
        if frame != nil { request() }
    }
    private func loaded(
        _ frame: Frame, _ preview: CGImage, _ looks: [Stock: CGImage], _ url: URL, _ id: UUID,
        _ gate: CGImage, _ proof: CGImage
    ) {
        guard id == loadID else { return }
        currentURL = url
        original = preview
        gateSource = gate
        gatePreview = proof
        result = nil
        self.frame = frame
        stocks = looks
        loading = false
        history = []
        future = []
        probe = nil
        fullPreview = false
        restore(edits[url] ?? initialRecipe)
        request()
    }

    func request() {
        guard let source, !loading else { return }
        lastFile = nil
        previewTask?.cancel()
        let r = recipe
        let negative = mode == .negative
        processing = true
        viewID = UUID()
        let id = viewID
        let full = fullPreview
        previewTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                try await Task.sleep(nanoseconds: full ? 230_000_000 : 45_000_000)
                let start = Date()
                let output = try Lab.shared.render(source, r, negative: negative, full: full)
                let histogram = Self.histogram(output.image)
                let elapsed = Int(Date().timeIntervalSince(start) * 1000)
                try Task.checkCancellation()
                await self?.show(output, histogram, elapsed, id)
            } catch is CancellationError {} catch {
                await self?.previewFailed(error.localizedDescription, id)
            }
        }
    }
    private func previewFailed(_ message: String, _ id: UUID) {
        guard id == viewID else { return }
        error = message
        processing = false
    }
    nonisolated static func histogram(_ image: CGImage) -> [Double] {
        var bins = [Double](repeating: 0, count: 96)
        guard let data = image.dataProvider?.data, let base = CFDataGetBytePtr(data) else { return [] }
        base.withMemoryRebound(to: UInt16.self, capacity: image.width * image.height * 4) { px in
            let step = max(1, image.width * image.height / 96000)
            for p in stride(from: 0, to: image.width * image.height, by: step) {
                let value = (Int(px[p * 4]) * 21 + Int(px[p * 4 + 1]) * 72 + Int(px[p * 4 + 2]) * 7)
                bins[min(95, value * 96 / 6_553_600)] += 1
            }
        }
        let peak = max(1, bins.max() ?? 1)
        return bins.map { sqrt($0 / peak) }
    }
    private func show(_ scan: Scan, _ histogram: [Double], _ elapsed: Int, _ id: UUID) {
        guard id == viewID else { return }
        result = scan.image
        processing = false
        hist = histogram
        let width = scan.image.width
        let height = scan.image.height
        let count =
            Int(recipe.settings(width, height, full: fullPreview).samples) * width * height
            * (recipe.stock == .silver ? 1 : 3)
        let sites =
            count >= 1_000_000_000
            ? String(format: "%.2f B", Double(count) / 1e9) : String(format: "%.1f M", Double(count) / 1e6)
        status =
            "\(scan.engine)   ·   " + (recipe.grain == 0 ? "Mean response" : sites + " sites")
            + "   ·   \(elapsed) ms"
        if mode == .probe { inspect() }
    }
    func inspect() {
        guard let image = source else { return }
        let p = point
        let r = recipe
        probeTask?.cancel()
        probeID = UUID()
        let id = probeID
        let full = fullPreview
        probeTask = Task.detached(priority: .utility) { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 75_000_000)
                let item = try Lab.shared.inspect(image, r, at: p, full: full)
                try Task.checkCancellation()
                await self?.showProbe(item, id)
            } catch {}
        }
    }
    private func showProbe(_ item: Inspection, _ id: UUID) {
        if id == probeID { probe = item }
    }

    func export() {
        guard let frame, canSave else { return }
        let panel = NSSavePanel()
        let fmt = format
        let r = recipe
        let stem = (frame.name as NSString).deletingPathExtension + (r.gate35 ? "-35mm" : "")
        panel.allowedContentTypes = [fmt.type]
        panel.nameFieldStringValue =
            "\(stem)-\(r.stock.rawValue.replacingOccurrences(of:" ",with:"-")).\(fmt.ext)"
        panel.prompt = "Export scan"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard !roll.contains(where: { $0.resolvingSymlinksInPath() == url.resolvingSymlinksInPath() }) else {
            error = "Choose a different name to keep your original intact."
            return
        }
        exportText = "Rendering scan"
        progress = 0
        lastFile = nil
        exportTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let scan = try Lab.shared.render(frame.negativeInput(r.gate35), r, full: true) { value in
                    Task { @MainActor [weak self] in
                        if self?.progress != nil { self?.progress = value * 0.92 }
                    }
                }
                try Task.checkCancellation()
                try Lab.shared.write(scan.image, format: fmt, to: url)
                await self?.finished(url, nil)
            } catch is CancellationError { await self?.finished(nil, nil) } catch {
                await self?.finished(nil, error.localizedDescription)
            }
        }
    }
    func applyToRoll() {
        initialRecipe = recipe
        edits.removeAll()
        batchSummary = "Applied the current settings to all \(roll.count) photos."
    }

    func exportRoll() {
        guard canSave, roll.count > 1 else { return }
        let panel = NSOpenPanel()
        panel.prompt = "Export roll"
        panel.message = "Choose a destination. A new folder will be created for your scans."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let root = panel.url else { return }
        if let currentURL { edits[currentURL] = recipe }
        let jobs = roll.map { ($0, edits[$0] ?? initialRecipe) }
        let fmt = format
        let folder = root.appendingPathComponent(
            "LumaGrain-" + String(UUID().uuidString.prefix(8)), isDirectory: true)
        progress = 0
        exportText = "Preparing roll"
        lastFile = nil
        batchFolder = nil
        exportTask = Task.detached(priority: .userInitiated) { [weak self] in
            var failures = [String]()
            var count = 0
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                for (index, job) in jobs.enumerated() {
                    try Task.checkCancellation()
                    await self?.batchStep(index, jobs.count)
                    do {
                        try autoreleasepool {
                            let (url, r) = job
                            let frame = try Frame(
                                Data(contentsOf: url, options: .mappedIfSafe), name: url.lastPathComponent)
                            let scan = try Lab.shared.render(frame.negativeInput(r.gate35), r, full: true)
                            let stem = String(url.deletingPathExtension().lastPathComponent.prefix(100))
                            let name = String(format: "%03d-", index + 1) + stem + "." + fmt.ext
                            try Task.checkCancellation()
                            try Lab.shared.write(
                                scan.image, format: fmt, to: folder.appendingPathComponent(name))
                        }
                        count += 1
                    } catch is CancellationError { throw CancellationError() } catch {
                        failures.append(job.0.lastPathComponent + " — " + error.localizedDescription)
                    }
                }
                await self?.batchDone(folder, count, jobs.count, failures, false)
            } catch is CancellationError {
                await self?.batchDone(folder, count, jobs.count, failures, true)
            } catch { await self?.finished(nil, error.localizedDescription) }
        }
    }
    private func batchStep(_ index: Int, _ total: Int) {
        exportText = "Rendering \(index+1) of \(total)"
        progress = Double(index) / Double(total)
    }
    private func batchDone(_ folder: URL, _ count: Int, _ total: Int, _ issues: [String], _ stopped: Bool) {
        progress = nil
        batchFolder = folder
        let status = stopped ? "Stopped." : "Finished."
        batchSummary =
            "\(status) Saved \(count) of \(total) scans to \(folder.lastPathComponent)."
            + (issues.isEmpty ? "" : "\n\n" + issues.prefix(8).joined(separator: "\n"))
    }
    func cancelExport() { exportTask?.cancel() }
    private func finished(_ url: URL?, _ message: String?) {
        progress = nil
        lastFile = url
        error = message
    }
}
