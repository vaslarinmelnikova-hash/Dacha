import SwiftUI
import PhotosUI

@main
struct AstraApp: App {
    @StateObject private var model = ScannerModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ScannerScreen(model: model, voice: model.voice)
                .preferredColorScheme(.dark)
                .tint(.mint)
                .onChange(of: phase) { _, new in
                    if new == .background { model.suspend() }
                }
        }
    }
}

enum Palette {
    static let aqua = Color(red: 0.46, green: 0.96, blue: 0.95)
    static let lilac = Color(red: 0.78, green: 0.71, blue: 1)
    static let ink = Color(red: 0.04, green: 0.04, blue: 0.105)
    static let violet = LinearGradient(colors: [Color(red: 0.54, green: 0.42, blue: 1),
                                                 Color(red: 0.39, green: 0.24, blue: 0.83)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct Orb: View {
    var body: some View {
        ZStack {
            ForEach([28.0, 118.0], id: \.self) { angle in
                Ellipse().inset(by: 2)
                    .stroke(LinearGradient(colors: [Palette.aqua, Palette.lilac, .purple],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5)
                    .frame(width: 24, height: 37).rotationEffect(.degrees(angle))
            }
            Image(systemName: "sparkle").font(.system(size: 15)).foregroundStyle(.white)
        }
        .frame(width: 38, height: 38)
        .shadow(color: .purple.opacity(0.45), radius: 8)
        .accessibilityHidden(true)
    }
}

private enum Panel: Identifiable {
    case assistant, sources
    var id: Self { self }
}

struct ScannerScreen: View {
    @ObservedObject var model: ScannerModel
    @ObservedObject var voice: Voice
    @State private var panel: Panel?
    @State private var pendingAction: (() -> Void)?
    @State private var photo: PhotosPickerItem?
    @State private var started = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if let glass = model.glass {
            GlassPreview(session: glass, image: model.image)
        } else {
            mobile
        }
    }

    private var mobile: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 710
            VStack(spacing: compact ? 10 : 16) {
                header
                Viewfinder(model: model)
                status
                HStack(spacing: 10) {
                    Button {
                        voice.stop()
                        panel = .assistant
                    } label: {
                        Label("Ассистент", systemImage: "waveform")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .foregroundStyle(Palette.aqua)
                    .background(Palette.aqua.opacity(0.11), in: Capsule())
                    primaryAction
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Palette.lilac)
                        .background(Palette.lilac.opacity(0.11), in: Capsule())
                        .disabled(model.image == nil || model.working)
                }
                .font(.subheadline.weight(.semibold))
                captureBar
                modes
            }
            .lineLimit(1)
            .minimumScaleFactor(0.76)
            .padding(.horizontal, compact ? 14 : 18)
            .padding(.vertical, compact ? 6 : 12)
        }
        .background {
            LinearGradient(colors: [Color(red: 0.13, green: 0.11, blue: 0.26), Palette.ink, Palette.ink],
                           startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .onAppear {
            guard !started else { return }
            started = true
            model.sample(.desk)
        }
        .onChange(of: photo) { _, selection in
            if let selection { model.photo(selection); photo = nil }
        }
        .onChange(of: panel) { _, value in
            if value != nil { model.awaitingCommand = true }
        }
        .sheet(item: $panel, onDismiss: {
            model.awaitingCommand = false
            if phase == .active { pendingAction?() }
            pendingAction = nil
        }) { current in
            switch current {
            case .assistant: AssistantPanel(model: model, voice: voice, pendingAction: $pendingAction)
            case .sources: SourcesPanel(model: model, pendingAction: $pendingAction)
            }
        }
        .fullScreenCover(item: $model.document) { document in
            DocumentScreen(document: document, voice: voice)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Orb()
            Text("ASTRA").font(.system(size: 21, weight: .bold, design: .rounded)).tracking(4)
            Spacer()
            Button { panel = .sources } label: {
                HStack(spacing: 7) {
                    Circle().fill(model.source.live && model.image != nil ? Palette.aqua : Palette.lilac)
                        .frame(width: 7, height: 7)
                    Text(model.source.title)
                    Image(systemName: "chevron.down").font(.caption2.bold())
                }
                .font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(height: 42)
                .background(.white.opacity(0.08), in: Capsule())
            }
            .accessibilityHint("Выбрать камеру, ASTRA Glass или пример")
            if case .phone(let front) = model.source {
                Button { model.stream(.phone(front: !front)) } label: {
                    Image(systemName: "camera.rotate").frame(width: 42, height: 42)
                }
                .accessibilityLabel("Сменить камеру")
            }
        }
    }

    @ViewBuilder private var primaryAction: some View {
        switch model.mode {
        case .vision:
            Button { model.run(.room) } label: { Label("Комната", systemImage: "house") }
        case .text:
            Button { model.run(.read) } label: { Label("Читать", systemImage: "text.viewfinder") }
        case .clock:
            Button { model.run(.clock) } label: { Label("Считать время", systemImage: "clock") }
        }
    }

    private var status: some View {
        HStack(spacing: 10) {
            if model.working { ProgressView().controlSize(.small) }
            else {
                Image(systemName: voice.listening || voice.speaking ? "waveform" : "scope")
                    .foregroundStyle(Palette.aqua)
            }
            Text(voice.listening ? "Слушаю…" : voice.error ?? model.status)
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if voice.speaking || model.working || !model.query.isEmpty || !model.message.isEmpty || voice.error != nil {
                Button { model.run(.stop) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.title3)
                }
                .accessibilityLabel("Остановить и сбросить")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 5)
        .frame(minHeight: 36)
    }

    private var captureBar: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $photo, matching: .images, photoLibrary: .shared()) {
                Image(systemName: "photo.on.rectangle").frame(width: 52, height: 54)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
            }
            .accessibilityLabel("Выбрать фото")
            Button { model.toggleCamera() } label: {
                Label(model.source.live ? "Стоп-кадр" : "Камера",
                      systemImage: model.source.live ? "pause.fill" : "camera.fill")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 54)
                    .background(Palette.violet, in: RoundedRectangle(cornerRadius: 18))
                    .shadow(color: .purple.opacity(0.24), radius: 12, y: 6)
            }
            Button {
                if voice.listening { voice.stop() }
                else { voice.listen { model.submit($0, spoken: true) } }
            } label: {
                Image(systemName: voice.listening ? "stop.fill" : "mic.fill")
                    .foregroundStyle(voice.listening ? Palette.ink : Palette.aqua)
                    .frame(width: 52, height: 54)
                    .background(voice.listening ? Palette.aqua : Palette.aqua.opacity(0.11),
                                in: RoundedRectangle(cornerRadius: 18))
            }
            .accessibilityLabel(voice.listening ? "Остановить микрофон" : "Сказать команду")
        }
        .font(.title3)
    }

    private var modes: some View {
        HStack(spacing: 4) {
            ForEach(ScanMode.allCases, id: \.self) { mode in
                let selected = model.mode == mode
                Button { model.select(mode) } label: {
                    Label(mode.rawValue, systemImage: mode.icon)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(selected ? Palette.lilac : .white.opacity(0.65))
                        .background(selected ? Palette.lilac.opacity(0.15) : .clear, in: Capsule())
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(4)
        .background(.white.opacity(0.045), in: Capsule())
        .disabled(model.working && model.image == nil)
    }
}
