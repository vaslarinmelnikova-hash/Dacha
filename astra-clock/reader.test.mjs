import test from 'node:test';
import assert from 'node:assert/strict';
import { readClock } from './reader.mjs';

// Rasterize independent test faces, including tick marks and uneven light.
function frame(h, m, { dark = false, offset = 0, second = null } = {}) {
  const data = new Uint8ClampedArray(320 * 320 * 4);
  const hands = [[30 * h + m / 2, 70, 5], [6 * m, 98, 3]];
  if (second !== null) hands.push([6 * second, 110, 1]);
  for (let i = 0; i < 320 * 320; i++) {
    const x = i % 320 - 160 - offset;
    const y = 160 - Math.floor(i / 320) + offset;
    const r = Math.hypot(x, y);
    const tick = r > 107 && r < 120 && Math.cos(60 * Math.atan2(y, x)) > .8;
    const ink = tick || r < 9 || hands.some(([angle, length, width]) => {
      const a = angle * Math.PI / 180;
      const along = x * Math.sin(a) + y * Math.cos(a);
      return along >= 0 && along < length && Math.abs(x * Math.cos(a) - y * Math.sin(a)) <= width;
    });
    const value = (ink !== dark ? 35 : 222) + x / 6;
    data.fill(value, i * 4, i * 4 + 3);
  }
  return { data, width: 320, height: 320 };
}

for (const [h, m, options] of [
  [1, 45], [10, 10, { dark: true }], [12, 25], [3, 0], [6, 0], [8, 53],
  [7, 17, { offset: 7 }], [4, 48, { second: 25 }], [11, 52],
]) {
  test(`reads ${h}:${m}`, () => {
    const result = readClock(frame(h, m, options), 120);
    assert.deepEqual([result?.hours, result?.minutes], [h, m]);
  });
}

test('does not invent a time on blank frames or coincident hands', () => {
  const blank = frame(3, 20);
  blank.data.fill(120);
  assert.equal(readClock(blank, 120), null);
  assert.equal(readClock(frame(12, 0), 120), null);
  assert.equal(readClock(frame(11, 59), 120), null);
});

test('does not extend the short hand into a nearby printed mark', () => {
  const face = frame(3, 0);
  for (let y = 156; y <= 164; y++) {
    for (let x = 236; x <= 260; x++) {
      const i = 4 * (y * 320 + x);
      face.data.fill(20, i, i + 3);
    }
  }
  const result = readClock(face, 120);
  assert.equal(result.hours, 3);
  assert.ok(result.hour.length < .65);
});
