import AppKit
import SwiftUI

@main
struct LumaGrainApp: App {
    @StateObject private var lab = Studio()
    var body: some Scene {
        Window("LumaGrain 2", id: "darkroom") {
            Darkroom(lab: lab).frame(minWidth: 990, minHeight: 706)
                .preferredColorScheme(.dark).tint(.gold)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    if lab.frame == nil && !lab.loading { lab.demo() }
                }
                .onOpenURL { url in if url.isFileURL { lab.open([url]) } }
        }
        .defaultSize(width: 1330, height: 855)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Photos…", action: lab.choose).keyboardShortcut("o").disabled(lab.busy)
                Button("Open Sample", action: lab.demo).disabled(lab.busy)
                Divider()
                Button("Export Scan…", action: lab.export).keyboardShortcut("e").disabled(!lab.canSave)
                Button("Export Roll…", action: lab.exportRoll).keyboardShortcut(
                    "e", modifiers: [.shift, .command]
                )
                .disabled(!lab.canSave || lab.roll.count < 2)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo", action: lab.undo).keyboardShortcut("z").disabled(
                    lab.history.isEmpty || lab.busy)
                Button("Redo", action: lab.redo).keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(lab.future.isEmpty || lab.busy)
            }
            CommandMenu("Film") {
                ForEach(Stock.allCases) { stock in
                    Button(stock.rawValue) { lab.recipe.stock = stock }.disabled(lab.busy)
                }
                Divider()
                Button("Compare") { lab.mode = lab.mode == .split ? .scan : .split }.keyboardShortcut(
                    "b", modifiers: [])
                Button("Negative") { lab.mode = lab.mode == .negative ? .scan : .negative }.keyboardShortcut(
                    "n", modifiers: [])
                Button("Microscope") { lab.mode = lab.mode == .probe ? .scan : .probe }.keyboardShortcut(
                    "m", modifiers: [])
                Button("Reset Adjustments", action: lab.reset).keyboardShortcut(
                    "r", modifiers: [.command, .shift]
                ).disabled(lab.busy)
            }
        }
    }
}

struct Darkroom: View {
    @ObservedObject var lab: Studio
    @ViewState private var targeted = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "camera.aperture").font(.system(size: 24, weight: .medium)).foregroundStyle(
                    Color.gold)
                Text("LumaGrain 2").font(.system(size: 17, weight: .bold)).tracking(-0.6)
                Divider().frame(height: 20).padding(.horizontal, 4)
                Button(action: lab.choose) { Label("Open photos", systemImage: "folder") }.buttonStyle(
                    ActionStyle()
                ).disabled(lab.busy)
                if lab.roll.count > 1 {
                    Button {
                        lab.load(lab.position - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .keyboardShortcut(.leftArrow, modifiers: []).disabled(lab.position == 0 || lab.busy)
                    Text("\(lab.position+1) / \(lab.roll.count)").font(.code)
                    Button {
                        lab.load(lab.position + 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .keyboardShortcut(.rightArrow, modifiers: []).disabled(
                        lab.position + 1 >= lab.roll.count || lab.busy)
                }
                Spacer(minLength: 8)
                if let frame = lab.frame {
                    Text(lab.isDemo ? "Calibration chart" : frame.name).font(
                        .system(size: 13, weight: .medium)
                    )
                    .lineLimit(1)
                    if frame.raw { Text("RAW").font(.code).foregroundStyle(Color.gold) }
                    Text(frame.dimensions).font(.code).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 8)
                Button(action: lab.undo) { Image(systemName: "arrow.uturn.backward") }.disabled(
                    lab.history.isEmpty || lab.busy
                ).help("Undo")
                Button(action: lab.redo) { Image(systemName: "arrow.uturn.forward") }.disabled(
                    lab.future.isEmpty || lab.busy
                ).help("Redo")
            }.buttonStyle(.plain).frame(height: 62).padding(.horizontal, 21).background(Color.panel)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Viewer(lab: lab)
                    Divider()
                    HStack(spacing: 8) {
                        if let url = lab.lastFile {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.gold)
                            Button("Show export in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }.buttonStyle(.plain)
                        } else {
                            Image(systemName: "externaldrive").foregroundStyle(Color.muted)
                            Text("Local processing")
                        }
                        Spacer()
                        Text(lab.status).font(.code)
                    }.font(.system(size: 11)).foregroundStyle(Color.muted).padding(.horizontal, 20).frame(
                        height: 35
                    ).background(Color.panel)
                }
                Divider()
                Controls(lab: lab)
            }
        }.background(Color.ink)
            .overlay {
                if lab.loading || lab.progress != nil {
                    ZStack {
                        Color.black.opacity(0.42)
                        VStack(spacing: 18) {
                            if let p = lab.progress {
                                Text(lab.exportText).font(.headline)
                                ProgressView(value: p).frame(width: 230)
                                Button("Cancel", action: lab.cancelExport).disabled(
                                    p >= 0.92 && lab.exportText == "Rendering scan")
                            } else {
                                ProgressView().controlSize(.small)
                                Text("Opening photograph…")
                            }
                        }.padding(28).background(Color.panel, in: RoundedRectangle(cornerRadius: 13))
                    }
                }
                if targeted {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(
                        Color.gold, style: StrokeStyle(lineWidth: 2, dash: [8, 5])
                    )
                    .padding(12).background(Color.gold.opacity(0.07)).allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty, lab.progress == nil else { return false }
                lab.open(files)
                return true
            } isTargeted: { value in
                targeted = value
            }
            .alert(
                "LumaGrain",
                isPresented: Binding(get: { lab.error != nil }, set: { if !$0 { lab.error = nil } })
            ) {
                Button("Open another photo…", action: lab.choose)
                Button("OK", role: .cancel) {}
            } message: {
                Text(lab.error ?? "")
            }
            .alert(
                "Roll",
                isPresented: Binding(
                    get: { lab.batchSummary != nil }, set: { if !$0 { lab.batchSummary = nil } })
            ) {
                if let folder = lab.batchFolder {
                    Button("Show in Finder") { NSWorkspace.shared.open(folder) }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(lab.batchSummary ?? "")
            }
    }
}

// Select the property wrapper explicitly when the SDK also offers a State macro.
typealias ViewState<Value> = SwiftUI.State<Value>
