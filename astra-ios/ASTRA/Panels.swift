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
    @Binding var pendingAction: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var address = "http://192.168.4.1/capture"
    @State private var allowServer = false
    @State private var external = false

    var body: some View {
        NavigationStack {
            List {
                Section("iPhone") {
                    Button("Основная камера", systemImage: "camera") { start(.phone(front: false)) }
                    Button("Фронтальная камера", systemImage: "camera.rotate") { start(.phone(front: true)) }
                }
                Section {
                    Text("Только изображение и голос. Покажите пальцем и скажите «Астра, переведи и прочитай вывеску».")
                        .font(.subheadline)
                    Picker("Камера", selection: $external) {
                        Text("iPhone").tag(false)
                        Text("Очки по Wi-Fi").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if external {
                        TextField("Адрес JPEG", text: $address)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        Text("Укажите локальный IPv4-адрес JPEG. HTTP не шифруется — используйте только доверенную сеть.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Toggle("Разрешить распознавание речи через серверы Apple", isOn: $allowServer)
                        .font(.subheadline)
                    Text("В Glass экран не гаснет, микрофон ждёт обращения «Астра». По умолчанию речь распознаётся только на устройстве. Если разрешить сеть, при отсутствии локального распознавания Apple может получать звук ещё до слова «Астра».")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Запустить Glass", systemImage: "eyeglasses") {
                        let input: Input = external ? .glasses : .phone(front: false)
                        let url = external ? address : nil
                        let server = allowServer
                        pendingAction = { model.stream(input, url: url, handsFree: true, allowServer: server) }
                        dismiss()
                    }
                    .disabled(external && CameraAddress.url(from: address) == nil)
                } header: {
                    Text("ASTRA Glass · без кнопок")
                } footer: {
                    Text("Ладонь — описание, V — чтение, кулак — стоп. Для выхода скажите «Астра, выход», держите кулак 3 секунды или сверните приложение.")
                }
                Section("Примеры без камеры") {
                    ForEach(Sample.allCases, id: \.self) { sample in
                        Button(sample.rawValue) {
                            dismiss()
                            model.sample(sample)
                        }
                    }
                }
            }
            .navigationTitle("Источник").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
        }
    }

    private func start(_ source: Input) {
        dismiss()
        model.stream(source)
    }
}
