export const labels = {
  person: 'Человек', bicycle: 'Велосипед', car: 'Автомобиль', motorcycle: 'Мотоцикл',
  airplane: 'Самолёт', bus: 'Автобус', train: 'Поезд', truck: 'Грузовик', boat: 'Лодка',
  'traffic light': 'Светофор', 'fire hydrant': 'Гидрант', 'stop sign': 'Знак «Стоп»',
  'parking meter': 'Паркомат', bench: 'Скамейка', bird: 'Птица', cat: 'Кошка',
  dog: 'Собака', horse: 'Лошадь', sheep: 'Овца', cow: 'Корова', elephant: 'Слон',
  bear: 'Медведь', zebra: 'Зебра', giraffe: 'Жираф', backpack: 'Рюкзак', umbrella: 'Зонт',
  handbag: 'Сумка', tie: 'Галстук', suitcase: 'Чемодан', frisbee: 'Фрисби', skis: 'Лыжи',
  snowboard: 'Сноуборд', 'sports ball': 'Мяч', kite: 'Воздушный змей', 'baseball bat': 'Бита',
  'baseball glove': 'Ловушка', skateboard: 'Скейтборд', surfboard: 'Доска для сёрфинга',
  'tennis racket': 'Ракетка', bottle: 'Бутылка', 'wine glass': 'Бокал', cup: 'Чашка',
  fork: 'Вилка', knife: 'Нож', spoon: 'Ложка', bowl: 'Миска', banana: 'Банан', apple: 'Яблоко',
  sandwich: 'Сэндвич', orange: 'Апельсин', broccoli: 'Брокколи', carrot: 'Морковь',
  'hot dog': 'Хот-дог', pizza: 'Пицца', donut: 'Пончик', cake: 'Торт', chair: 'Стул',
  couch: 'Диван', 'potted plant': 'Растение', bed: 'Кровать', 'dining table': 'Стол',
  toilet: 'Унитаз', tv: 'Экран', laptop: 'Ноутбук', mouse: 'Мышь', remote: 'Пульт',
  keyboard: 'Клавиатура', 'cell phone': 'Телефон', microwave: 'Микроволновка',
  oven: 'Духовка', toaster: 'Тостер', sink: 'Раковина', refrigerator: 'Холодильник',
  book: 'Книга', clock: 'Часы', vase: 'Ваза', scissors: 'Ножницы', 'teddy bear': 'Мишка',
  'hair drier': 'Фен', toothbrush: 'Зубная щётка',
};

// Normalized results are relative to the entire frame supplied to both tasks.
// Scale only at paint time, including after orientation changes and letterboxing.
export function project(box, view) {
  return {
    x: view.x + box.x * view.w, y: view.y + box.y * view.h,
    w: box.w * view.w, h: box.h * view.h,
  };
}

export function fit(width, height, area, cover = false) {
  const scale = (cover ? Math.max : Math.min)(area.w / width, area.h / height);
  const w = width * scale, h = height * scale;
  return { x: area.x + (area.w - w) / 2, y: area.y + (area.h - h) / 2, w, h };
}

const colors = ['#68faff', '#c6a8ff', '#83ffc7'];

// Reduce jitter without dragging boxes across the screen after a fast pan.
// A missing detection is removed immediately, not extrapolated.
export function stabilize(boxes, previous = []) {
  const available = new Set(previous);
  return boxes.map((box, i) => {
    let match, best = .5;
    for (const old of available) {
      if (old.name !== box.name) continue;
      const w = Math.min(box.x + box.w, old.x + old.w) - Math.max(box.x, old.x);
      const h = Math.min(box.y + box.h, old.y + old.h) - Math.max(box.y, old.y);
      if (w <= 0 || h <= 0) continue;
      const overlap = w * h / (old.w * old.h + box.w * box.h - w * h);
      if (overlap > best) {
        best = overlap;
        match = old;
      }
    }
    if (!match) return { ...box, color: colors[i % colors.length] };
    available.delete(match);
    const smoothed = { ...box, color: match.color };
    for (const key of ['x', 'y', 'w', 'h', 'score']) {
      smoothed[key] = box[key] * .65 + match[key] * .35;
    }
    return smoothed;
  });
}

const fingers = [
  [0, 1, 2, 3, 4], [5, 6, 7, 8], [9, 10, 11, 12], [13, 14, 15, 16],
  [17, 18, 19, 20], [0, 5, 9, 13, 17, 0],
];

function drawHand(ctx, palm, view) {
  const points = palm.map(p => [view.x + p.x * view.w, view.y + p.y * view.h]);
  ctx.save();
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  for (const chain of fingers) {
    ctx.beginPath();
    for (const i of chain) ctx.lineTo(...points[i]);
    ctx.lineWidth = 4;
    ctx.strokeStyle = '#19103899';
    ctx.stroke();
    ctx.lineWidth = 2;
    ctx.strokeStyle = '#d2b4ff';
    ctx.stroke();
  }
  points.forEach(([x, y], i) => {
    const tip = i > 0 && i % 4 === 0;
    ctx.beginPath();
    ctx.arc(x, y, tip ? 5 : 3, 0, Math.PI * 2);
    ctx.fillStyle = tip ? colors[0] : '#faf6ff';
    ctx.strokeStyle = '#673bae';
    ctx.lineWidth = 1.5;
    ctx.fill();
    ctx.stroke();
    if (tip) {
      ctx.beginPath();
      ctx.arc(x, y, 9, 0, Math.PI * 2);
      ctx.strokeStyle = '#adfaffbd';
      ctx.stroke();
    }
  });
  ctx.restore();
}

function drawBox(ctx, { x, y, w, h }, color) {
  ctx.save();
  const arm = Math.min(w / 4, h / 4, 23);
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, arm / 2);
  ctx.fillStyle = color + '0e';
  ctx.strokeStyle = color + '66';
  ctx.fill();
  ctx.stroke();
  ctx.beginPath();
  for (const dx of [1, -1]) {
    for (const dy of [1, -1]) {
      const px = x + (dx < 0 ? w : 0), py = y + (dy < 0 ? h : 0);
      ctx.moveTo(px + dx * arm, py);
      ctx.arcTo(px, py, px, py + dy * arm, arm / 2);
      ctx.lineTo(px, py + dy * arm);
    }
  }
  ctx.lineWidth = 2.5;
  ctx.lineCap = 'round';
  ctx.strokeStyle = color;
  ctx.shadowColor = color;
  ctx.shadowBlur = 8;
  ctx.stroke();
  ctx.restore();
}

export function drawScene(ctx, result, view, area) {
  const occupied = [];
  result.boxes.forEach((box, index) => {
    const rect = project(box, view);
    const color = box.color || colors[index % colors.length];
    drawBox(ctx, rect, color);

    const name = labels[box.name] || box.name;
    ctx.font = '600 14px system-ui';
    const width = Math.ceil(ctx.measureText(name).width) + 75;
    const x = Math.max(area.x, Math.min(rect.x, area.x + area.w - width));
    const clamp = y => Math.max(area.y, Math.min(y, area.y + area.h - 34));
    const y = [rect.y - 42, rect.y + 8, rect.y + rect.h - 42, rect.y + rect.h + 8]
      .map(clamp).find(y => occupied.every(o =>
        x > o.x + o.width || x + width < o.x || Math.abs(y - o.y) >= 38));
    if (y === undefined) return;
    occupied.push({ x, y, width });
    ctx.beginPath();
    ctx.roundRect(x, y, width, 33, 10);
    ctx.fillStyle = '#0d0d27e8';
    ctx.strokeStyle = color + 'aa';
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = '#fff';
    ctx.fillText(name, x + 12, y + 22);
    ctx.fillStyle = color;
    ctx.font = '600 13px system-ui';
    ctx.fillText(`${Math.round(box.score * 100)}%`, x + width - 46, y + 22);
  });
  for (const palm of result.palms) drawHand(ctx, palm, view);
}
