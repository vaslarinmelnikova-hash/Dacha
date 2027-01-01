const normalize = text => text.toLowerCase().replace(/ё/g, 'е').replace(/[^\p{L}\d]+/gu, ' ').trim();

const commands = [
  ['read', /^(?:прочитай|читай|прочти|озвучь|распознай)(?: мне)?(?: текст| надпись| что написано)?(?: вслух)?$|^что (?:тут |здесь )?написано$/],
  ['translate', /^(?:переведи|перевод|перевести|озвучь перевод|прочитай перевод)(?: текст| текста| надпись)?(?: на (?:русский|английский))?(?: и (?:прочитай|озвучь))?$/],
  ['describe', /^(?:что (?:ты )?видишь|что (?:это|передо мной|в кадре|вокруг)|опиши(?: сцену| фото| кадр| картинку| что видишь)?)$/],
  ['camera', /^(?:(?:открой|открыть|включи|запусти) камеру|камера)$/],
  ['room', /^(?:анализ комнаты|(?:проанализируй|осмотри|изучи|опиши) комнату|что в комнате)$/],
  ['stop', /^(?:стоп|остановись|останови|отмена|отмени|хватит|замолчи|прекрати)$/],
  ['repeat', /^(?:повтори(?: еще раз| ответ)?|еще раз|повтор)$/],
  ['help', /^(?:помощь|помоги|что (?:ты )?умеешь|(?:покажи )?команды|список команд)$/],
];

export function parseCommand(text) {
  const phrase = normalize(text).replace(/^(?:астра|astra)(?: |$)/, '')
    .replace(/(?:^| )пожалуйста(?= |$)/g, '').trim();
  for (const [action, pattern] of commands) {
    if (pattern.test(phrase)) return { action };
  }
  const search = phrase.match(/^(?:найди|найти|поищи|ищи|покажи|поиск|где(?: находится| находятся)?) (.+)$/);
  const query = search?.[1].replace(/^(?:(?:мне|мой|моя|мою|мое|мои)(?: |$))+/, '');
  return query ? { action: 'find', query } : { action: 'unknown' };
}

// Compare whole phrases: «машина» and «стиральная машина» are distinct.
const endings = /(?:ами|ями|ьев|ого|ая|ую|ые|ый|ой|ья|ов|ом|ах|ях|ам|ям|ью|[аяоеуыиюь])(?= |$)/g;
const stem = text => normalize(text).replace(endings, '');
const aliases = new Map();
for (const group of [
  ['телефон', 'мобильный телефон', 'сотовый телефон', 'мобильный', 'сотовый', 'мобильник', 'мобилка', 'смартфон', 'айфон'],
  ['экран', 'телевизор', 'монитор', 'тв', 'телек'], ['ноутбук', 'ноут', 'лэптоп'],
  ['компьютер', 'комп', 'пк'], ['мышь', 'мышка', 'компьютерная мышь'],
  ['пульт', 'пульт управления', 'пульт от телевизора'], ['чашка', 'кружка', 'стакан'],
  ['растение', 'цветок', 'цветка', 'цветы', 'комнатное растение'], ['светильник', 'лампа', 'торшер'],
  ['скамья', 'скамейка', 'лавочка'], ['ковер', 'ковра', 'коврик'], ['диван', 'софа'],
  ['стиральная машина', 'стиралка', 'стиральная машинка'], ['посудомойка', 'посудомоечная машина'],
  ['микроволновка', 'микроволновая печь', 'свч'], ['раковина', 'мойка', 'умывальник'],
  ['часы', 'настенные часы'], ['зубная щетка', 'щетка'], ['книга', 'книжка'],
  ['автомобиль', 'машина', 'авто'], ['человек', 'люди', 'людей'],
  ['кошка', 'кот', 'котенок', 'котенка', 'кошек'], ['собака', 'пес', 'пса', 'щенок', 'щенка'],
]) {
  for (const word of group) aliases.set(stem(word), group[0]);
}

export function matchesObject(query, name) {
  const wanted = stem(query), label = stem(name);
  return !!wanted && (aliases.get(wanted) ?? wanted) === (aliases.get(label) ?? label);
}

const distance = (a, b) => Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);

export function classifyGesture(palm) {
  if (!Array.isArray(palm) || palm.length !== 21) return null;
  for (const p of palm) {
    if (!Number.isFinite(p?.x) || !Number.isFinite(p.y) || !Number.isFinite(p.z)) return null;
  }
  // Straightness and reach from the wrist are independent of hand rotation and side.
  let extended = 0;
  for (const i of [5, 9, 13, 17]) {
    const [base, pip, dip, tip] = palm.slice(i, i + 4);
    const a = distance(base, pip), b = distance(pip, dip), c = distance(dip, tip);
    if (!a || !b || !c) return null;
    const distal = b + c;
    const straightness = distance(base, tip) / (a + distal);
    const reach = (distance(palm[0], tip) - distance(palm[0], pip)) / distal;
    extended <<= 1;
    if (straightness > .88 && reach > .45) extended++;
    else if (!(straightness < .75 && reach < .2)) return null;
  }
  if (extended === 0b1111) return 'palm';
  if (extended === 0b1100) return 'victory';
  return extended === 0 ? 'fist' : null;
}

export function createGestureGate() {
  let candidate = null, since = 0, last = null, readyAt = 0;
  return (gesture, nowMs) => {
    if (gesture !== candidate) {
      // One missed frame should not rearm a held pose.
      if (!candidate && nowMs - since >= 250) last = null;
      candidate = gesture;
      since = nowMs;
    }
    if (!gesture || gesture === last || nowMs < readyAt || nowMs - since < 850) return null;
    last = gesture;
    readyAt = nowMs + 1800;
    return gesture;
  };
}
