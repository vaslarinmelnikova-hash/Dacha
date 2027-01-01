import SwiftUI
import Translation

struct DocumentScreen: View {
    let document: Document
    @ObservedObject var voice: Voice
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var original = ""
    @State private var translated = ""
    @State private var russian = false
    @State private var showTranslation = false
    @State private var configuration: TranslationSession.Configuration?
    @State private var busy = false
    @State private var note = ""
    @State private var readResult = false
    @State private var opened = false
    @FocusState private var editing: Bool

    private var displayed: String { showTranslation ? translated : original }
    private var empty: Bool { original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                HStack {
                    Button("Оригинал") { voice.stop(); showTranslation = false }
                        .foregroundStyle(showTranslation ? .secondary : .primary)
                        .frame(maxWidth: .infinity)
                    Button("Перевод") { requestTranslation(speak: false) }
                        .foregroundStyle(showTranslation ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .disabled(empty)
                }
                .font(.headline).padding(14)
                .background(.white.opacity(0.09), in: Capsule())
                .disabled(busy)

                if busy {
                    Spacer()
                    ProgressView("Перевожу на устройстве…")
                    Spacer()
                } else if showTranslation {
                    ScrollView {
                        Text(translated).font(.title2).lineSpacing(7).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    TextEditor(text: $original)
                        .font(.title2).lineSpacing(7).scrollContentBackground(.hidden)
                        .focused($editing)
                        .onChange(of: original) { _, text in
                            guard editing else { return }
                            voice.stop()
                            translated = ""
                            russian = isRussian(text)
                            note = ""
                        }
                }
                if let info = voice.error ?? (note.isEmpty ? nil : note) {
                    Text(info).font(.footnote).foregroundStyle(.secondary)
                }
                HStack(spacing: 15) {
                    Button(russian ? "RU → EN" : "EN → RU") {
                        voice.stop()
                        russian.toggle()
                        translated = ""
                        showTranslation = false
                        note = "Язык оригинала изменён"
                    }
                    .font(.subheadline.bold())
                    Button {
                        UIPasteboard.general.string = displayed
                        note = "Текст скопирован"
                    } label: { Image(systemName: "doc.on.doc") }
                    .accessibilityLabel("Скопировать")
                    .disabled(empty)
                    Button {
                        if voice.speaking { voice.stop() } else { read() }
                    } label: {
                        Label(voice.speaking ? "Стоп" : "Озвучить", systemImage: voice.speaking ? "stop.fill" : "speaker.wave.2")
                            .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(.white).background(Palette.violet, in: Capsule())
                    }
                    .disabled(empty)
                }
                .disabled(busy)
            }
            .padding(18)
            .background(Palette.ink)
            .navigationTitle("Текст").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") { voice.stop(); dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if editing {
                        Button("Готово") { editing = false }
                    } else {
                        Button(action: microphone) {
                            Image(systemName: voice.listening ? "stop.circle" : "mic")
                        }
                        .accessibilityLabel("Команда для текста")
                        .disabled(busy || empty)
                    }
                }
            }
            .onAppear {
                guard !opened else { return }
                opened = true
                original = document.text
                russian = isRussian(original)
                if empty { note = "Не удалось прочитать кадр. Введите текст или переснимите ближе." }
                else if document.translate { requestTranslation(speak: document.autoplay) }
                else if document.autoplay { read() }
                else { note = "Оригинал можно исправить перед переводом" }
            }
            .onDisappear { busy = false; voice.stop() }
            .translationTask(configuration) { session in
                guard busy else { return }
                do {
                    let response = try await session.translate(original)
                    guard !Task.isCancelled, busy else { return }
                    translated = response.targetText
                    showTranslation = true
                    if readResult && phase == .active { read() }
                } catch {
                    note = "Перевод не выполнен. Проверьте доступность языков и загрузку словарей Apple."
                }
                busy = false
                configuration = nil
            }
        }
    }

    private func isRussian(_ text: String) -> Bool {
        text.filter { ("а"..."я").contains($0.lowercased()) || $0.lowercased() == "ё" }.count * 2
            > text.filter(\.isLetter).count
    }

    private func read() {
        voice.speak(displayed, language: russian != showTranslation ? "ru-RU" : "en-US")
    }

    private func microphone() {
        if voice.listening { voice.stop(); return }
        voice.listen { phrase in
            switch Command.parse(phrase) {
            case .read, .repeatAnswer: read()
            case .translate: requestTranslation(speak: true)
            case .stop: voice.stop()
            default: note = "Скажите «Прочитай» или «Переведи»."
            }
        }
    }

    private func requestTranslation(speak: Bool) {
        editing = false
        voice.stop()
        note = ""
        if !translated.isEmpty {
            showTranslation = true
            if speak { read() }
            return
        }
        readResult = speak
        busy = true
        configuration = TranslationSession.Configuration(
            source: Locale.Language(identifier: russian ? "ru" : "en"),
            target: Locale.Language(identifier: russian ? "en" : "ru"))
    }
}
