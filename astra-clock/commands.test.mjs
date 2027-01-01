import test from 'node:test';
import assert from 'node:assert/strict';
import { parseCommand, matchesObject, classifyGesture, createGestureGate } from './commands.mjs';

test('search preserves the full object phrase without the wake word or polite fillers', () => {
  for (const phrase of ['Астра, найди телефон!', 'Где мой телефон?', 'Покажи мне телефон',
    '  АСТРА... пожалуйста,   поищи телефон. ', 'Найди, пожалуйста, телефон']) {
    assert.deepEqual(parseCommand(phrase), { action: 'find', query: 'телефон' });
  }
  assert.deepEqual(parseCommand('Где находится стиральная машина?'),
    { action: 'find', query: 'стиральная машина' });
});

test('voice actions accept common Russian variants and reject incomplete or unrelated speech', () => {
  for (const [action, phrases] of Object.entries({
    read: ['прочитай текст', 'что здесь написано?'],
    translate: ['переведи', 'переведи текст', 'переведи на русский'],
    describe: ['что ты видишь?', 'опиши сцену'],
    camera: ['открой камеру', 'включи камеру'],
    room: ['анализ комнаты', 'проанализируй комнату'],
    stop: ['стоп', 'остановись'],
    repeat: ['повтори', 'ещё раз'],
    help: ['помощь', 'что ты умеешь?', 'покажи команды'],
    unknown: ['', 'найди', 'покажи мне', 'астранавт', 'не открывай камеру', 'сколько стоит телефон'],
  })) {
    for (const phrase of phrases) {
      assert.deepEqual(parseCommand(phrase), { action }, phrase);
      assert.deepEqual(parseCommand(`Астра, ${phrase}`), { action }, phrase);
    }
  }
});

test('object matching handles forms and synonyms across camera and room labels', () => {
  for (const [query, label] of [
    ['смартфон', 'Телефон'], ['мобильные телефоны', 'Телефон'], ['КРУЖКУ!', 'Чашка'],
    ['человека', 'Человек'], ['людей', 'Человек'], ['кошку', 'Кошка'], ['кота', 'Кошка'],
    ['телевизор', 'Экран'], ['стулья', 'Стул'], ['книгу', 'Книга'], ['мышку', 'Мышь'],
    ['стиральную машину', 'Стиральная машина'], ['лампу', 'Светильник'], ['двери', 'Дверь'],
    ['скамейку', 'Скамья'], ['ковер', 'Ковёр'], ['зубную щетку', 'Зубная щётка'],
    ['знак стоп', 'Знак «Стоп»'], ['машину', 'Автомобиль'],
  ]) assert.ok(matchesObject(query, label), `${query} → ${label}`);
  for (const [query, label] of [['стол', 'Столешница'], ['машина', 'Стиральная машина'],
    ['телефон', 'Экран'], ['кот', 'Кровать'], ['', 'Чашка'], ['', '']]) {
    assert.equal(matchesObject(query, label), false);
  }
});

function hand(open) {
  const points = Array.from({ length: 21 }, () => ({ x: .5, y: .8, z: 0 }));
  for (const [finger, base] of [5, 9, 13, 17].entries()) {
    const x = .35 + finger * .1;
    points[base] = { x, y: .5, z: 0 };
    points[base + 1] = { x, y: .35, z: 0 };
    points[base + 2] = open[finger] ? { x, y: .25, z: 0 } : { x, y: .4, z: -.09 };
    points[base + 3] = open[finger] ? { x, y: .17, z: 0 } : { x, y: .49, z: -.05 };
  }
  return points;
}

test('gestures use the four non-thumb fingers, independent of hand orientation', () => {
  for (const [open, gesture] of [
    [[1, 1, 1, 1], 'palm'], [[1, 1, 0, 0], 'victory'], [[0, 0, 0, 0], 'fist'],
    [[1, 0, 0, 0], null], [[0, 0, 1, 1], null],
  ]) {
    const points = hand(open);
    assert.equal(classifyGesture(points), gesture);
    assert.equal(classifyGesture(points.map(({ x, y, z }) => ({ x: y / 2, y: x / 2, z: z / 2 }))), gesture);
  }
});

test('uncertain, degenerate or missing landmarks do not trigger gestures', () => {
  const bent = hand([1, 1, 1, 1]);
  bent[8] = { x: .43, y: .31, z: 0 };
  const collapsed = hand([1, 1, 1, 1]);
  collapsed[7] = collapsed[8];
  for (const points of [bent, collapsed, null, [], Array(21), Array(21).fill(bent[0]), hand([]).slice(1)]) {
    assert.equal(classifyGesture(points), null);
  }
});

test('gate requires a stable hold and a real release before repeating', () => {
  const gate = createGestureGate();
  assert.equal(gate('palm', 0), null);
  assert.equal(gate('palm', 849), null);
  assert.equal(gate('palm', 850), 'palm');
  assert.equal(gate('palm', 3000), null);
  assert.equal(gate(null, 3100), null);
  assert.equal(gate('palm', 3200), null);
  assert.equal(gate('palm', 4200), null);
  assert.equal(gate(null, 4300), null);
  assert.equal(gate('palm', 4900), null);
  assert.equal(gate('palm', 5750), 'palm');
});

test('gate resets unstable candidates and applies cooldown across gestures', () => {
  const gate = createGestureGate();
  assert.equal(gate('palm', 0), null);
  assert.equal(gate('victory', 800), null);
  assert.equal(gate('palm', 900), null);
  assert.equal(gate('palm', 1300), null);
  assert.equal(gate('palm', 1800), 'palm');
  assert.equal(gate('fist', 1900), null);
  assert.equal(gate('fist', 2800), null);
  assert.equal(gate('fist', 3600), 'fist');
});
