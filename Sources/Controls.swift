import SwiftUI

extension Color {
    static let ink = Color(red: 0.061, green: 0.063, blue: 0.069)
    static let panel = Color(red: 0.104, green: 0.108, blue: 0.117)
    static let lift = Color.white.opacity(0.065)
    static let rule = Color.white.opacity(0.095)
    static let gold = Color(red: 1, green: 0.644, blue: 0.30)
    static let muted = Color(white: 0.67)
}
extension Font {
    static let code = Font.system(size: 11, weight: .medium, design: .monospaced)
}
struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(
            Color.muted)
    }
}
struct ActionStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 13).frame(height: 31)
            .foregroundStyle(primary ? Color.black : .white)
            .background(primary ? Color.gold : .lift, in: RoundedRectangle(cornerRadius: 7))
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.65 : 1)
    }
}
struct Knob: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let reset: Double
    var unit: String
    init(
        _ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ reset: Double,
        _ unit: String = ""
    ) {
        self.name = name
        self._value = value
        self.range = range
        self.reset = reset
        self.unit = unit
    }
    @Environment(\.isEnabled) var enabled
    var body: some View {
        HStack(spacing: 12) {
            Text(name).frame(width: 68, alignment: .leading)
            GeometryReader { geo in
                let width = max(geo.size.width - 10, 1)
                let d = range.upperBound - range.lowerBound
                let t = (value - range.lowerBound) / d
                let origin = range.lowerBound < 0 ? -range.lowerBound / d : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.18)).frame(height: 3)
                    Capsule().fill(Color.gold).frame(width: abs(t - origin) * width, height: 3).offset(
                        x: 5 + min(t, origin) * width)
                    Circle().fill(.white).frame(width: 10, height: 10).shadow(radius: 2).offset(x: t * width)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { event in
                        let f = min(1, max(0, (event.location.x - 5) / width))
                        value = ((range.lowerBound + f * d) * 100).rounded() / 100
                    })
            }
            .frame(height: 22)
            Text(String(format: unit == " EV" ? "%+.2f" : "%.2f", value) + unit).font(.code)
                .foregroundStyle(value == reset ? Color.muted : .gold).frame(width: 61, alignment: .trailing)
        }
        .font(.system(size: 12)).frame(height: 26)
        .opacity(enabled ? 1 : 0.4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { value = reset }
        .help("Double-click the label to reset " + name.lowercased())
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
        .accessibilityValue(String(format: "%.2f", value))
        .accessibilityAdjustableAction { dir in
            value = min(range.upperBound, max(range.lowerBound, value + (dir == .increment ? 0.05 : -0.05)))
        }
    }
}

struct Controls: View {
    @ObservedObject var lab: Studio
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Caption("Film stock")
                        Spacer()
                        Button("Reset", action: lab.reset).buttonStyle(.plain).foregroundStyle(Color.muted)
                            .font(.system(size: 11))
                    }
                    HStack(spacing: 8) {
                        ForEach(Stock.allCases) { stock in
                            let active = stock == lab.recipe.stock
                            Button {
                                lab.recipe.stock = stock
                            } label: {
                                VStack(spacing: 8) {
                                    GeometryReader { g in
                                        if let image = lab.stocks[stock] {
                                            Image(decorative: image, scale: 1).resizable().scaledToFill()
                                                .frame(width: g.size.width, height: g.size.height).clipped()
                                        } else {
                                            Color.lift
                                        }
                                    }.frame(height: 58).clipShape(RoundedRectangle(cornerRadius: 5))
                                        .padding(3).overlay(
                                            RoundedRectangle(cornerRadius: 8).stroke(
                                                active ? Color.gold : .clear, lineWidth: 1.6))
                                    Text(stock.rawValue).font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(active ? Color.gold : .white)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).help(stock.tag)
                        }
                    }
                    Text(lab.recipe.stock.tag).font(.system(size: 11)).foregroundStyle(Color.muted)
                    Divider()
                    HStack {
                        Caption("Exposure")
                        Spacer()
                        Canvas { ctx, size in
                            let n = CGFloat(max(1, lab.hist.count))
                            for (i, level) in lab.hist.enumerated() {
                                let rect = CGRect(
                                    x: CGFloat(i) * size.width / n, y: (1 - level) * size.height,
                                    width: size.width / n, height: size.height * level)
                                ctx.fill(Path(rect), with: .color(.white.opacity(0.45)))
                            }
                        }.frame(width: 133, height: 30).accessibilityLabel("Scan luminance histogram")
                    }
                    VStack(spacing: 4) {
                        Knob("Light", $lab.recipe.exposure, -3...3, 0, " EV")
                        Knob("Warmth", $lab.recipe.warmth, -1...1, 0)
                        Knob("Contrast", $lab.recipe.contrast, 0.55...1.6, 1.04)
                        Knob("Saturation", $lab.recipe.saturation, 0...2, 1).disabled(
                            lab.recipe.stock == .silver)
                    }
                    Divider()
                    HStack {
                        Caption("Emulsion")
                        Spacer()
                        Button {
                            lab.recipe.seed = UInt32.random(in: 1...99999)
                        } label: {
                            Label("Reseed", systemImage: "dice")
                        }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Color.muted)
                            .help("Change the random grain pattern")
                    }
                    VStack(spacing: 4) {
                        Knob("Halation", $lab.recipe.halation, 0...2, 0.85)
                        Knob("Radius", $lab.recipe.radius, 0.25...4, 1, "×")
                        Knob("Grain", $lab.recipe.grain, 0...1.5, 0.72)
                        Knob("Size", $lab.recipe.size, 0.3...5, 1, "×")
                        Knob("Develop", $lab.recipe.development, 0.4...1.8, 1, "×")
                        Knob("Diffusion", $lab.recipe.softness, 0...3, 1, "×")
                        Knob("Scan", $lab.recipe.printEV, -2...2, 0, " EV")
                        Knob("Fade", $lab.recipe.fade, 0...0.65, 0.025)
                        Knob("Vignette", $lab.recipe.vignette, 0...1, 0.14)
                    }
                    if lab.roll.count > 1 {
                        Button("Apply settings to entire roll", action: lab.applyToRoll)
                            .buttonStyle(ActionStyle()).frame(maxWidth: .infinity)
                    }
                }.padding(20)
            }
            Divider()
            VStack(spacing: 12) {
                Picker("Gate", selection: $lab.recipe.gate35) {
                    Text("Original frame").tag(false)
                    Text("35 mm  ·  3:2").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
                    .help("35 mm centre-crops to 3:2 and caps the scan at 4032 pixels on the long edge.")
                HStack {
                    Caption(lab.outputSize)
                    Spacer()
                    Picker("Format", selection: $lab.format) {
                        ForEach(Format.allCases) { fmt in Text(fmt.rawValue).tag(fmt) }
                    }.labelsHidden().fixedSize()
                }
                Button(action: lab.export) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("Export scan").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }.keyboardShortcut("e", modifiers: .command)
                    .buttonStyle(ActionStyle(primary: true)).disabled(!lab.canSave)
                if lab.roll.count > 1 {
                    Button("Export roll (\(lab.roll.count))…", action: lab.exportRoll)
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                }
            }.padding(20)
        }
        .disabled(lab.busy).frame(width: 314).background(Color.panel)
    }
}
