// ADE20K is zero-based. Exclude background surfaces and outdoor categories.
const regions = {
  7: 'Кровать', 8: 'Окно', 10: 'Шкаф', 14: 'Дверь', 15: 'Стол',
  17: 'Растение', 18: 'Шторы', 19: 'Стул', 22: 'Картина', 23: 'Диван',
  24: 'Полка', 27: 'Зеркало', 28: 'Ковёр', 30: 'Кресло', 33: 'Стол',
  35: 'Шкаф', 36: 'Светильник', 37: 'Ванна', 39: 'Подушка', 44: 'Комод',
  47: 'Раковина', 49: 'Камин', 50: 'Холодильник', 53: 'Лестница',
  57: 'Подушка', 58: 'Дверь', 59: 'Лестница', 62: 'Стеллаж', 63: 'Жалюзи',
  64: 'Столик', 65: 'Унитаз', 69: 'Скамья', 70: 'Столешница', 71: 'Плита',
  74: 'Компьютер', 75: 'Кресло', 81: 'Полотенце', 85: 'Люстра', 89: 'Экран',
  97: 'Пуф', 107: 'Стиральная машина', 110: 'Табурет', 112: 'Корзина',
  117: 'Колыбель', 118: 'Духовка', 124: 'Микроволновка', 129: 'Посудомойка',
  133: 'Вытяжка', 134: 'Бра', 135: 'Ваза', 139: 'Вентилятор', 143: 'Экран',
  145: 'Душ', 146: 'Батарея', 148: 'Часы',
};

// This checkpoint emits the original one-based Objects365 IDs, not the
// zero-based indices of the label list in its Transformers config.
const objects = {
  3: 'Стул', 7: 'Светильник', 10: 'Стол', 11: 'Чашка', 13: 'Шкаф',
  17: 'Картина', 19: 'Книга', 21: 'Коробка', 25: 'Скамья', 26: 'Растение',
  29: 'Подушка', 31: 'Ваза', 38: 'Экран', 42: 'Колонка', 45: 'Урна',
  48: 'Табурет', 51: 'Диван', 53: 'Корзина', 60: 'Гитара', 61: 'Ковёр',
  62: 'Телефон', 70: 'Полотенце', 74: 'Ноутбук', 76: 'Кровать', 77: 'Кран',
  80: 'Зеркало', 81: 'Розетка', 82: 'Раковина', 84: 'Кондиционер', 95: 'Часы',
  99: 'Стол', 107: 'Клавиатура', 111: 'Вентилятор', 116: 'Мышь', 122: 'Тумба',
  133: 'Пульт', 134: 'Холодильник', 135: 'Духовка', 143: 'Пианино',
  150: 'Плита', 154: 'Унитаз', 164: 'Микроволновка', 168: 'Столик',
  169: 'Столик', 176: 'Батарея', 192: 'Ванна', 202: 'Вытяжка', 210: 'Чайник',
  214: 'Кофемашина', 219: 'Проектор', 221: 'Стиральная машина',
  223: 'Принтер', 276: 'Роутер', 278: 'Тостер', 302: 'Душ', 311: 'Посудомойка',
};

export const roomLabels = new Set([...Object.values(regions), ...Object.values(objects)]);

// Appliance close-ups are easily confused with plumbing and kitchen fixtures.
// Prefer the object detector over uncertain semantic regions for these.
const fixtures = new Set(['Раковина', 'Ванна', 'Унитаз', 'Плита', 'Духовка',
  'Микроволновка', 'Стиральная машина', 'Посудомойка', 'Вытяжка', 'Батарея']);

// Flood-fill each component separately: two wardrobes on opposite sides of
// a room must not turn into a single box covering the entire photo.
export function segmentRoom({ labels, scores }) {
  const [, height, width] = labels.dims;
  const seen = new Uint8Array(width * height);
  const boxes = [];
  for (let i = 0; i < seen.length; i++) {
    const name = regions[labels.data[i]];
    if (!name || seen[i]) continue;
    let left = width, right = 0, top = height, bottom = 0, sum = 0;
    const queue = [i];
    seen[i] = 1;
    function visit(index) {
      if (!seen[index] && regions[labels.data[index]] === name) {
        seen[index] = 1;
        queue.push(index);
      }
    }
    for (const index of queue) {
      const x = index % width, y = Math.floor(index / width);
      left = Math.min(left, x);
      right = Math.max(right, x);
      top = Math.min(top, y);
      bottom = Math.max(bottom, y);
      sum += scores.data[index];
      if (x > 0) visit(index - 1);
      if (x + 1 < width) visit(index + 1);
      if (y > 0) visit(index - width);
      if (y + 1 < height) visit(index + width);
    }
    const score = sum / queue.length;
    if (queue.length < seen.length * .005 || score < (fixtures.has(name) ? .7 : .5)) continue;
    boxes.push({ name, score, x: left / width, y: top / height,
      w: (right - left + 1) / width, h: (bottom - top + 1) / height });
  }
  return boxes;
}

export function detectRoom({ labels, scores, boxes }, crop = { x: 0, y: 0, w: 1, h: 1 }) {
  const found = [];
  const clamp = n => Math.max(0, Math.min(1, n));
  scores.data.forEach((score, i) => {
    const name = objects[labels.data[i]];
    if (!name || score < (name === 'Кондиционер' ? .25 : .5)) return;
    const [cx, cy, w, h] = boxes.data.subarray(i * 4, i * 4 + 4);
    const x = clamp((cx - w / 2 - crop.x) / crop.w);
    const y = clamp((cy - h / 2 - crop.y) / crop.h);
    const right = clamp((cx + w / 2 - crop.x) / crop.w);
    const bottom = clamp((cy + h / 2 - crop.y) / crop.h);
    if (right <= x || bottom <= y) return;
    found.push({ name, score, x, y, w: right - x, h: bottom - y });
  });
  return found;
}

export function mergeRoom(boxes) {
  const kept = [];
  for (const box of boxes.sort((a, b) => b.score - a.score)) {
    const duplicate = kept.some(other => {
      if (other.name !== box.name) return false;
      const w = Math.min(box.x + box.w, other.x + other.w) - Math.max(box.x, other.x);
      const h = Math.min(box.y + box.h, other.y + other.h) - Math.max(box.y, other.y);
      return w > 0 && h > 0 && w * h > .65 * Math.min(box.w * box.h, other.w * other.h);
    });
    if (!duplicate) kept.push(box);
  }
  return kept;
}
