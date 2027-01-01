import SwiftUI

struct AssistantPanel: View {
    @ObservedObject var model: ScannerModel
    @ObservedObject var voice: Voice
    @Binding var pendingAction: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var phrase = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Button {
                        if voice.listening { voice.stop() }
                        else {
                            voice.listen { text in
                                pendingAction = { model.submit(text, spoken: true) }
                                dismiss()
                            }
                        }
                    } label: {
                        Image(systemName: voice.listening ? "waveform" : "mic.fill")
                            .font(.largeTitle).foregroundStyle(.white)
                            .frame(width: 78, height: 78).background(Palette.violet, in: Circle())
                            .shadow(color: .purple.opacity(0.65), radius: 18)
                    }
                    .accessibilityLabel(voice.listening ? "Остановить микрофон" : "Сказать команду")
                    .padding(.top, 18)
                    Text(voice.error ?? (voice.listening ? "Слушаю…" : "Скажите «Астра, найди телефон»"))
                        .font(.headline).multilineTextAlignment(.center)
                    HStack {
                        TextField("Команда или предмет", text: $phrase)
                            .submitLabel(.search).onSubmit(submit)
                        Button(action: submit) {
                            Image(systemName: "arrow.up.circle.fill").font(.title)
                        }
                        .accessibilityLabel("Выполнить")
                    }
                    .padding().background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 17))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        action("Что в кадре?", "viewfinder", .describe)
                        action("Комната", "house", .room)
                        action("Читать вслух", "speaker.wave.2", .read)
                        action("Перевести", "character.bubble", .translate)
                    }
                    Toggle("Жесты в камере", isOn: $model.gestures)
                        .font(.headline).tint(Palette.aqua)
                    Text("Покажите одну руку примерно на секунду. Ладонь — описание, V — чтение, кулак — остановка. Между командами уберите руку.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Микрофон включается по нажатию для одной команды. Если локальное распознавание недоступно, речь может обрабатываться Apple.")
                }
                .font(.footnote)
                .padding(20)
            }
            .background(Palette.ink)
            .navigationTitle("Ассистент").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
            .onDisappear { if voice.listening { voice.stop() } }
        }
    }

    private func submit() {
        let text = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        pendingAction = { model.submit(text, spoken: false) }
        dismiss()
    }

    private func action(_ label: String, _ icon: String, _ command: Command) -> some View {
        Button {
            pendingAction = { model.run(command, spoken: command == .read) }
            dismiss()
        } label: {
            Label(label, systemImage: icon)
                .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Palette.aqua.opacity(0.085), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

struct SourcesPanel: View {
    @ObservedObject var model: ScannerModel
    @Environment(\.dismiss) private var dismiss
    @State private var address = "http://192.168.4.1/capture"

    var body: some View {
        NavigationStack {
            List {
                Section("iPhone") {
                    Button("Основная камера", systemImage: "camera") { start(.phone(front: false)) }
                    Button("Фронтальная камера", systemImage: "camera.rotate") { start(.phone(front: true)) }
                }
                Section("Примеры без камеры") {
                    ForEach(Sample.allCases, id: \.self) { sample in
                        Button(sample.rawValue) {
                            dismiss()
                            model.sample(sample)
                        }
                    }
                }
                Section {
                    TextField("Адрес JPEG", text: $address)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Button("Подключить по Wi-Fi", systemImage: "eyeglasses") { start(.glasses) }
                        .disabled(CameraAddress.url(from: address) == nil)
                } header: {
                    Text("ASTRA Glass · эксперимент")
                } footer: {
                    Text("Подключитесь к той же Wi-Fi сети, что и камера. Укажите локальный IPv4-адрес отдельного JPEG-кадра. HTTP не шифруется — используйте только доверенную сеть. Звук идёт через iPhone или гарнитуру.")
                }
            }
            .navigationTitle("Источник").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
        }
    }

    private func start(_ source: Input) {
        dismiss()
        model.stream(source, url: source == .glasses ? address : nil)
    }
}
