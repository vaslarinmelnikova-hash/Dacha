import CoreGraphics
import CoreML
import Foundation
import Vision

/// Accessed serially by Analysis. The room model is loaded only on demand.
final class ObjectDetector {
    private var models: [String: MLModel] = [:]

    func detect(_ image: CGImage, room: Bool) throws -> [Detection] {
        let model = try load("LWDetrTiny")
        guard let constraint = model.modelDescription.inputDescriptionsByName["pixels"]?.imageConstraint
        else { throw CocoaError(.coderReadCorrupt) }

        // Both models expect the entire upright frame stretched to 512x512.
        // Normalized output coordinates then map directly back to the source.
        let pixels = try MLFeatureValue(cgImage: image, constraint: constraint, options: [
            .cropAndScale: VNImageCropAndScaleOption.scaleFill.rawValue
        ])
        let input = try MLDictionaryFeatureProvider(dictionary: ["pixels": pixels])
        var results = try objects(model.prediction(from: input))
        if room {
            try Task.checkCancellation()
            let segmenter = try load("EfficientViT")
            results += try regions(segmenter.prediction(from: input))
        }

        // A segmentation region may cover only part of a detected object.
        // Compare against the smaller area, keeping separate instances.
        var kept: [Detection] = []
        for result in results.sorted(by: { $0.score > $1.score }) {
            let duplicate = kept.contains { other in
                guard other.name == result.name else { return false }
                let overlap = other.rect.intersection(result.rect)
                return !overlap.isNull && overlap.width * overlap.height > 0.65 * min(
                    other.rect.width * other.rect.height, result.rect.width * result.rect.height
                )
            }
            if !duplicate { kept.append(result) }
        }
        return kept
    }

    private func load(_ name: String) throws -> MLModel {
        if let cached = models[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc")
        else { throw CocoaError(.fileNoSuchFile) }
        let model = try MLModel(contentsOf: url, configuration: MLModelConfiguration())
        models[name] = model
        return model
    }

    private func objects(_ output: MLFeatureProvider) throws -> [Detection] {
        guard let scores = output.featureValue(for: "scores")?.multiArrayValue,
              let labels = output.featureValue(for: "labels")?.multiArrayValue,
              let boxes = output.featureValue(for: "boxes")?.multiArrayValue,
              scores.shape == [1, 100], labels.shape == scores.shape, boxes.shape == [1, 100, 4]
        else { throw CocoaError(.coderReadCorrupt) }
        let frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        var results: [Detection] = []
        for index in 0..<scores.count {
            let i = NSNumber(value: index)
            let id = labels[[0, i]].intValue
            let score = scores[[0, i]].doubleValue
            let threshold = id == 84 ? 0.25 : (id == 1 ? 0.35 : 0.45)
            guard score >= threshold, let name = Self.objectNames[id] else { continue }
            let cx = boxes[[0, i, 0]].doubleValue
            let cy = boxes[[0, i, 1]].doubleValue
            let w = boxes[[0, i, 2]].doubleValue
            let h = boxes[[0, i, 3]].doubleValue
            guard cx.isFinite, cy.isFinite, w > 0, h > 0, w.isFinite, h.isFinite else { continue }
            let rect = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h).intersection(frame)
            if !rect.isEmpty { results.append(Detection(name: name, score: score, rect: rect)) }
        }
        return results
    }

    private func regions(_ output: MLFeatureProvider) throws -> [Detection] {
        guard let scores = output.featureValue(for: "scores")?.multiArrayValue,
              let labels = output.featureValue(for: "labels")?.multiArrayValue,
              scores.shape == [1, 64, 64], labels.shape == scores.shape
        else { throw CocoaError(.coderReadCorrupt) }
        let size = 64
        var names = [String?](repeating: nil, count: labels.count)
        var confidence = [Double](repeating: 0, count: labels.count)
        for i in names.indices {
            let point: [NSNumber] = [0, NSNumber(value: i / size), NSNumber(value: i % size)]
            names[i] = Self.regionNames[labels[point].intValue]
            confidence[i] = scores[point].doubleValue
        }

        // Flood-fill each connected component, not the entire class mask.
        var results: [Detection] = []
        for start in names.indices {
            guard let name = names[start] else { continue }
            var stack = [start]
            names[start] = nil
            var left = size, right = 0, top = size, bottom = 0
            var count = 0, sum = 0.0
            func visit(_ neighbor: Int) {
                if names[neighbor] == name {
                    names[neighbor] = nil
                    stack.append(neighbor)
                }
            }
            while let i = stack.popLast() {
                let x = i % size, y = i / size
                left = min(left, x)
                top = min(top, y)
                right = max(right, x + 1)
                bottom = max(bottom, y + 1)
                count += 1
                sum += confidence[i]
                if x > 0 { visit(i - 1) }
                if x + 1 < size { visit(i + 1) }
                if y > 0 { visit(i - size) }
                if y + 1 < size { visit(i + size) }
            }
            let score = sum / Double(count)
            guard Double(count) >= 0.005 * Double(labels.count),
                  score >= (Self.fixtures.contains(name) ? 0.7 : 0.5) else { continue }
            let scale = Double(size)
            let rect = CGRect(x: Double(left) / scale, y: Double(top) / scale,
                              width: Double(right - left) / scale, height: Double(bottom - top) / scale)
            results.append(Detection(name: name, score: score, rect: rect))
        }
        return results
    }

    // LW-DETR emits one-based Objects365 IDs, unlike its zero-based config.
    // Include common COCO objects, appliances and everyday search targets.
    private static let objectNames: [Int: String] = [
        1: "Человек", 2: "Кроссовки", 3: "Стул", 4: "Обувь", 5: "Шляпа",
        6: "Автомобиль", 7: "Светильник", 8: "Очки", 9: "Бутылка", 10: "Стол",
        11: "Чашка", 12: "Фонарь", 13: "Шкаф", 14: "Сумка", 15: "Браслет",
        16: "Тарелка", 17: "Картина", 18: "Шлем", 19: "Книга", 20: "Перчатки",
        21: "Коробка", 22: "Лодка", 23: "Туфли", 24: "Цветок", 25: "Скамейка",
        26: "Растение", 27: "Миска", 28: "Флаг", 29: "Подушка", 30: "Сапоги",
        31: "Ваза", 32: "Микрофон", 33: "Ожерелье", 34: "Кольцо", 35: "Автомобиль",
        36: "Бокал", 37: "Ремень", 38: "Экран", 39: "Рюкзак", 40: "Зонт",
        41: "Светофор", 42: "Колонка", 43: "Часы", 44: "Галстук", 45: "Урна",
        46: "Тапочки", 47: "Велосипед", 48: "Табурет", 49: "Ведро", 50: "Фургон",
        51: "Диван", 52: "Сандалии", 53: "Корзина", 54: "Барабан", 55: "Ручка",
        56: "Автобус", 57: "Птица", 58: "Туфли", 59: "Мотоцикл", 60: "Гитара",
        61: "Ковёр", 62: "Телефон", 63: "Хлеб", 64: "Камера", 65: "Банка",
        66: "Грузовик", 67: "Дорожный конус", 69: "Спасательный круг", 70: "Полотенце",
        71: "Мягкая игрушка", 72: "Свеча", 73: "Парусник", 74: "Ноутбук", 76: "Кровать",
        77: "Кран", 78: "Палатка", 79: "Лошадь", 80: "Зеркало", 81: "Розетка",
        82: "Раковина", 83: "Яблоко", 84: "Кондиционер", 85: "Нож", 89: "Вилка",
        90: "Дорожный знак", 91: "Воздушный шар", 92: "Штатив", 93: "Собака",
        94: "Ложка", 95: "Часы", 96: "Кастрюля", 97: "Корова", 98: "Торт",
        99: "Стол", 100: "Овца", 101: "Вешалка", 102: "Доска", 103: "Салфетка",
        104: "Рыба", 105: "Апельсин", 107: "Клавиатура", 108: "Помидор", 111: "Вентилятор",
        113: "Банан", 114: "Бейсбольная перчатка", 115: "Самолёт", 116: "Мышь",
        117: "Поезд", 118: "Тыква", 119: "Мяч", 120: "Лыжи", 121: "Чемодан",
        122: "Тумба", 123: "Чайник", 124: "Телефон", 125: "Тележка", 126: "Наушники",
        127: "Автомобиль", 128: "Знак «Стоп»", 130: "Самокат", 131: "Коляска",
        133: "Пульт", 134: "Холодильник", 135: "Духовка", 136: "Лимон", 137: "Утка",
        138: "Бита", 139: "Камера наблюдения", 140: "Кошка", 141: "Кувшин",
        142: "Брокколи", 143: "Пианино", 144: "Пицца", 145: "Слон", 146: "Скейтборд",
        147: "Доска для сёрфинга", 150: "Плита", 151: "Пончик", 153: "Морковь",
        154: "Унитаз", 155: "Воздушный змей", 156: "Клубника", 157: "Мяч", 158: "Лопата",
        159: "Перец", 160: "Компьютер", 161: "Туалетная бумага", 164: "Микроволновка",
        165: "Голубь", 166: "Мяч", 167: "Разделочная доска", 168: "Столик", 169: "Столик",
        170: "Ножницы", 171: "Маркер", 173: "Лестница", 174: "Сноуборд", 176: "Батарея",
        177: "Гидрант", 178: "Мяч", 179: "Зебра", 180: "Виноград", 181: "Жираф",
        182: "Картофель", 185: "Скрипка", 186: "Яйцо", 187: "Огнетушитель",
        189: "Пожарная машина", 192: "Ванна", 193: "Инвалидная коляска", 195: "Портфель",
        196: "Огурец", 199: "Груша", 200: "Грузовик", 201: "Гамбургер", 202: "Вытяжка",
        203: "Удлинитель", 205: "Ракетка", 208: "Наушники", 209: "Маска", 210: "Чайник",
        211: "Мяч", 212: "Корабль", 214: "Кофемашина", 219: "Проектор", 220: "Фрисби",
        221: "Стиральная машина", 223: "Принтер", 224: "Арбуз", 226: "Салфетка",
        227: "Зубная щётка", 228: "Мороженое", 232: "Весы", 235: "Хот-дог", 236: "Блендер",
        239: "Кошелёк", 240: "Мяч", 244: "Планшет", 249: "Скорая помощь", 250: "Паркомат",
        252: "Ключ", 257: "Щётка", 266: "Сэндвич", 269: "Плита", 270: "Веник",
        276: "Роутер", 278: "Тостер", 284: "Плоскогубцы", 287: "Молоток", 293: "Отвёртка",
        294: "Мыло", 296: "Медведь", 302: "Душ", 311: "Посудомойка", 317: "Калькулятор",
        328: "Дрель", 329: "Фен", 336: "Швабра", 352: "Расчёска"
    ]

    // ADE20K uses zero-based IDs. Ignore surfaces and outdoor classes.
    private static let regionNames: [Int: String] = [
        7: "Кровать", 8: "Окно", 10: "Шкаф", 14: "Дверь", 15: "Стол", 17: "Растение",
        18: "Шторы", 19: "Стул", 22: "Картина", 23: "Диван", 24: "Полка", 27: "Зеркало",
        28: "Ковёр", 30: "Кресло", 33: "Стол", 35: "Шкаф", 36: "Светильник", 37: "Ванна",
        39: "Подушка", 44: "Комод", 47: "Раковина", 49: "Камин", 50: "Холодильник",
        53: "Лестница", 57: "Подушка", 58: "Дверь", 59: "Лестница", 62: "Стеллаж",
        63: "Жалюзи", 64: "Столик", 65: "Унитаз", 69: "Скамейка", 70: "Столешница",
        71: "Плита", 74: "Компьютер", 75: "Кресло", 81: "Полотенце", 85: "Люстра",
        89: "Экран", 97: "Пуф", 107: "Стиральная машина", 110: "Табурет", 112: "Корзина",
        117: "Колыбель", 118: "Духовка", 124: "Микроволновка", 129: "Посудомойка",
        133: "Вытяжка", 134: "Бра", 135: "Ваза", 139: "Вентилятор", 143: "Экран",
        145: "Душ", 146: "Батарея", 148: "Часы"
    ]
    private static let fixtures: Set<String> = [
        "Раковина", "Ванна", "Унитаз", "Плита", "Духовка", "Микроволновка",
        "Стиральная машина", "Посудомойка", "Вытяжка", "Батарея"
    ]
}
