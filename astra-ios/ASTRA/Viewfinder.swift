import SwiftUI

struct Viewfinder: View {
    @ObservedObject var model: ScannerModel

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let frame = model.image {
                    let preview = Image(decorative: frame, scale: 1)
                    let size = fitted(frame, inside: proxy.size)
                    if !model.source.live {
                        preview.resizable().scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped().blur(radius: 25).opacity(0.38)
                    }
                    preview.resizable().frame(width: size.width, height: size.height)
                        .overlay { annotations(size) }
                } else {
                    Image(systemName: "viewfinder").font(.system(size: 60, weight: .thin))
                        .foregroundStyle(Palette.lilac)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(.black.opacity(0.38))
            .overlay(alignment: .topLeading) { badge.padding(14) }
            .overlay(alignment: .bottom) { footer }
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(.white.opacity(0.15), lineWidth: 1)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func fitted(_ frame: CGImage, inside bounds: CGSize) -> CGSize {
        let scale = min(bounds.width / CGFloat(frame.width), bounds.height / CGFloat(frame.height))
        return CGSize(width: CGFloat(frame.width) * scale, height: CGFloat(frame.height) * scale)
    }

    @ViewBuilder private func annotations(_ size: CGSize) -> some View {
        switch model.mode {
        case .vision:
            let boxes = Array(model.visible.prefix(6))
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(boxes.indices, id: \.self) { index in
                    let item = boxes[index]
                    let rect = item.rect.applying(.init(scaleX: size.width, y: size.height))
                    let color = index.isMultiple(of: 2) ? Palette.aqua : Palette.lilac
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(color, lineWidth: 1.6)
                        .background(color.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                    if index < 3 {
                        HStack(spacing: 5) {
                            Text(item.name)
                            Text("\(Int(item.score * 100))%").foregroundStyle(color)
                        }
                        .font(.caption.bold())
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(Palette.ink.opacity(0.9), in: RoundedRectangle(cornerRadius: 9))
                        .frame(width: 138, alignment: .leading)
                        .offset(x: max(0, min(size.width - 138, rect.minX)), y: max(0, rect.minY - 30))
                    }
                }
            }
        case .clock:
            let diameter = min(size.width, size.height) * 0.75
            Circle().stroke(Palette.aqua, style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                .frame(width: diameter, height: diameter)
                .overlay { Image(systemName: "plus").foregroundStyle(Palette.aqua) }
        case .text:
            RoundedRectangle(cornerRadius: 14)
                .inset(by: 10)
                .stroke(Palette.aqua.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [14, 8]))
        }
    }

    @ViewBuilder private var badge: some View {
        if case .demo(let sample) = model.source {
            Label(sample.rawValue, systemImage: "photo")
                .font(.caption.bold()).padding(.horizontal, 12).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
        } else if model.gestures && model.source.live {
            Label(model.pose?.rawValue ?? "Жесты", systemImage: "hand.raised")
                .font(.caption.bold()).padding(10)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }

    @ViewBuilder private var footer: some View {
        if model.mode == .text {
            Button { model.run(.translate) } label: {
                Label("Перевести", systemImage: "character.bubble")
                    .font(.subheadline.bold()).padding(.horizontal, 18).padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .disabled(model.working || model.image == nil)
            .padding(.bottom, 14)
        } else if model.mode == .vision && !model.source.live && !model.detections.isEmpty {
            let names = Array(Set(model.detections.map(\.name))).sorted()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(names, id: \.self) { name in
                        let active = Command.objectKey(name) == Command.objectKey(model.query)
                        Button {
                            if active { model.clearSearch() }
                            else { model.run(.search(name)) }
                        } label: {
                            Text(name).font(.subheadline.weight(.medium))
                                .foregroundStyle(active ? Palette.aqua : .white)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Palette.ink.opacity(0.85), in: Capsule())
                                .overlay { Capsule().stroke(active ? Palette.aqua : .white.opacity(0.2)) }
                        }
                    }
                }
                .padding(14)
            }
        }
    }
}
