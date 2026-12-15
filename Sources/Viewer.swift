import SwiftUI

struct Viewer: View {
    @ObservedObject var lab: Studio
    @ViewState private var split = 0.5
    @ViewState private var zoom = 1.0
    @ViewState private var pan = CGSize.zero
    @GestureState private var moving = CGSize.zero
    @GestureState private var pinch = 1.0

    private func bounds(_ drag: CGSize, _ size: CGSize, _ canvas: CGSize) -> CGSize {
        let dx = max(0, (size.width - canvas.width) / 2)
        let dy = max(0, (size.height - canvas.height) / 2)
        return CGSize(width: min(dx, max(-dx, drag.width)), height: min(dy, max(-dy, drag.height)))
    }
    private func fit() {
        zoom = 1
        pan = .zero
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(Mode.allCases, id: \.self) { option in
                    Button {
                        lab.mode = option
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: option.symbol)
                            Text(option.rawValue).fixedSize()
                        }.font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 11).frame(height: 28)
                            .foregroundStyle(lab.mode == option ? Color.white : .muted)
                            .background(
                                lab.mode == option ? Color.white.opacity(0.105) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain)
                }
                Spacer()
                if lab.processing { ProgressView().controlSize(.small) }
                Button {
                    lab.fullPreview.toggle()
                } label: {
                    Text(lab.fullPreview ? "Full res" : "Preview").font(.code)
                        .foregroundStyle(lab.fullPreview ? Color.gold : .muted)
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 11))
                }.buttonStyle(.plain)
                    .help("Toggle between the quick preview and the full-resolution scan")
            }.padding(.horizontal, 19).frame(height: 54)
            GeometryReader { geo in
                if let image = lab.result ?? lab.source {
                    let scale = min(
                        geo.size.width / CGFloat(image.width), geo.size.height / CGFloat(image.height))
                    let z = min(20, max(1, zoom * pinch))
                    let size = CGSize(
                        width: CGFloat(image.width) * scale * z, height: CGFloat(image.height) * scale * z)
                    let offset = bounds(
                        CGSize(width: pan.width + moving.width, height: pan.height + moving.height), size,
                        geo.size)
                    ZStack {
                        Image(decorative: image, scale: 1).resizable().interpolation(z > 5 ? .none : .high)
                        if lab.mode == .split, let original = lab.source {
                            Image(decorative: original, scale: 1).resizable()
                                .mask(alignment: .leading) { Rectangle().frame(width: size.width * split) }
                            Rectangle().fill(.white).frame(width: 1.5).shadow(radius: 3)
                                .overlay {
                                    Image(systemName: "arrow.left.and.right").font(
                                        .system(size: 12, weight: .bold)
                                    ).foregroundStyle(.black)
                                        .frame(width: 31, height: 31).background(.white, in: Circle()).shadow(
                                            radius: 3)
                                }
                                .offset(x: (split - 0.5) * size.width)
                        }
                        if lab.mode == .probe {
                            Circle().stroke(.white, lineWidth: 1.5).frame(width: 25, height: 25)
                                .background(Circle().fill(.black.opacity(0.12)))
                                .overlay(Circle().fill(Color.gold).frame(width: 4, height: 4))
                                .shadow(radius: 2).position(
                                    x: size.width * lab.point.x, y: size.height * lab.point.y)
                        }
                    }.frame(width: size.width, height: size.height).contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .updating($moving) { value, state, _ in
                                    if lab.mode != .split && lab.mode != .probe { state = value.translation }
                                }.onChanged { v in
                                    let x = max(0, min(1, v.location.x / size.width))
                                    let y = max(0, min(1, v.location.y / size.height))
                                    if lab.mode == .split { split = x }
                                    if lab.mode == .probe {
                                        lab.point = CGPoint(x: x, y: y)
                                        lab.inspect()
                                    }
                                }.onEnded { value in
                                    if lab.mode != .split && lab.mode != .probe {
                                        pan = bounds(
                                            CGSize(
                                                width: pan.width + value.translation.width,
                                                height: pan.height + value.translation.height), size, geo.size
                                        )
                                    }
                                }
                        )
                        .simultaneousGesture(
                            MagnifyGesture().updating($pinch) { v, state, _ in state = v.magnification }
                                .onEnded { v in
                                    zoom = max(1, min(20, zoom * v.magnification))
                                    if zoom == 1 { fit() }
                                }
                        )
                        .onTapGesture(count: 2) { if zoom > 1 { fit() } else { zoom = 2 } }
                        .position(
                            x: geo.size.width / 2 + offset.width, y: geo.size.height / 2 + offset.height)
                }
            }.clipped().padding(.horizontal, 22)
            if lab.mode == .probe { Microscope(lab: lab).padding(.horizontal, 22).padding(.top, 12) }
            HStack(spacing: 13) {
                Text(hint).font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(1)
                Spacer()
                Button {
                    zoom = max(1, zoom / 1.5)
                    if zoom == 1 { fit() }
                } label: {
                    Image(systemName: "minus")
                }
                Button(action: fit) {
                    Text(zoom == 1 ? "Fit" : String(format: "%.1f×", zoom)).font(.code).frame(width: 46)
                }
                Button {
                    zoom = min(20, zoom * 1.5)
                } label: {
                    Image(systemName: "plus")
                }
                Divider().frame(height: 15)
                Button(action: fit) { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help(
                    "Fit image")
            }.buttonStyle(.plain).font(.system(size: 12)).padding(.horizontal, 23).frame(height: 51)
        }
        .onChange(of: lab.frame?.name) { _, _ in fit() }
        .onChange(of: lab.mode) { _, mode in if mode == .split || mode == .probe { fit() } }
    }

    var hint: String {
        switch lab.mode {
        case .scan:
            return lab.isDemo ? "Sample  ·  Drop photos here to develop" : "Pinch to zoom  ·  Drag to pan"
        case .split: return "Original  /  Scan     ·     Drag to compare"
        case .negative: return "Dye negative  ·  Export saves the positive scan"
        case .probe: return "Click or drag on the image to sample a cell"
        }
    }
}

struct Microscope: View {
    @ObservedObject var lab: Studio
    @ViewState private var tilt = 0.40
    var body: some View {
        HStack(spacing: 18) {
            if let image = lab.result {
                let w = min(34, image.width)
                let h = min(34, image.height)
                let x = max(0, min(image.width - w, Int(lab.point.x * CGFloat(image.width)) - w / 2))
                let y = max(0, min(image.height - h, Int(lab.point.y * CGFloat(image.height)) - h / 2))
                if let crop = image.cropping(to: CGRect(x: x, y: y, width: w, height: h)) {
                    Image(decorative: crop, scale: 1).resizable().interpolation(.none).frame(
                        width: 106, height: 106
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }
            }
            if let item = lab.probe {
                let masks = [item.sample.rMask, item.sample.gMask, item.sample.bMask]
                let colors = [Color(red: 1, green: 0.34, blue: 0.26), Color.mint, Color.cyan]
                Canvas { context, size in
                    for l in (0..<3).reversed() {
                        let dy = CGFloat(2 - l) * 29 + 7
                        for i in 0..<32 {
                            let row = Double(i / 8)
                            let col = Double(i % 8)
                            let cx = 9 + (col + row * tilt) * (size.width - 20) / 10
                            let cy = dy + row * 10
                            let active = (masks[l] & (UInt32(1) << i)) != 0
                            let r: CGFloat = active ? 4 : 2.4
                            let rect = CGRect(x: cx - r, y: cy - r * 0.74, width: r * 2, height: r * 1.48)
                            context.fill(
                                Path(ellipseIn: rect), with: .color(colors[l].opacity(active ? 0.95 : 0.16)))
                        }
                    }
                }.frame(maxWidth: 245).frame(height: 106)
                    .contentShape(Rectangle()).gesture(
                        DragGesture().onChanged { v in tilt = max(0, min(1, v.location.x / 185)) })
                VStack(alignment: .leading, spacing: 9) {
                    Text("CELL  \(item.x), \(item.y)").font(.code).foregroundStyle(Color.muted)
                    ForEach(0..<3, id: \.self) { i in
                        Text(["R", "G", "B"][i] + "  \(masks[i].nonzeroBitCount) / 32").font(.code)
                            .foregroundStyle(colors[i])
                    }
                }.frame(minWidth: 105, alignment: .leading)
            } else {
                ProgressView()
            }
            Spacer(minLength: 0)
        }.padding(14).background(Color.panel, in: RoundedRectangle(cornerRadius: 9))
    }
}
