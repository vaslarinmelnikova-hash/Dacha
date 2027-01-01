import test from 'node:test';
import assert from 'node:assert/strict';
import { detectRoom, mergeRoom, segmentRoom } from './room.mjs';

function mask(data, width, confidence = .8) {
  return {
    labels: { dims: [1, data.length / width, width], data: BigInt64Array.from(data, BigInt) },
    scores: { data: data.map(() => confidence) },
  };
}

test('a gap between two wardrobes stays clear, including across row boundaries', () => {
  const boxes = segmentRoom(mask([35, 0, 0, 35, 10, 0, 0, 35], 4));
  assert.deepEqual(boxes, [
    { name: 'Шкаф', score: .8, x: 0, y: 0, w: .25, h: 1 },
    { name: 'Шкаф', score: .8, x: .75, y: 0, w: .25, h: 1 },
  ]);
});

test('segmentation retains an edge door but skips uncertain areas, specks and surfaces', () => {
  const data = Array(400).fill(0);
  data[0] = data[20] = 14;
  data[10] = 7;
  assert.deepEqual(segmentRoom(mask(data, 20)), [
    { name: 'Дверь', score: .8, x: 0, y: 0, w: .05, h: .1 },
  ]);
  assert.deepEqual(segmentRoom(mask(data, 20, .4)), []);
});

test('Objects365 ids match the exported logits, not the zero-based config', () => {
  const boxes = detectRoom({
    labels: { data: [13n, 76n, 84n, 84n, 7n, 0n] },
    scores: { data: [.8, .88, .35, .1, .25, .99] },
    boxes: { data: new Float32Array(Array(6).fill([.5, .5, .5, .5]).flat()) },
  });
  assert.deepEqual(boxes.map(b => b.name), ['Шкаф', 'Кровать', 'Кондиционер']);
});

test('padded detections are unprojected, clipped and discarded outside the photo', () => {
  const boxes = detectRoom({
    labels: { data: [84n, 84n] },
    scores: { data: [.6, .8] },
    boxes: { data: new Float32Array([.5, .5, .25, .5, .9, .9, .05, .05]) },
  }, { x: .25, y: .375, w: .5, h: .25 });
  assert.deepEqual(boxes, [{ name: 'Кондиционер', score: .6, x: .25, y: 0, w: .5, h: 1 }]);
});

test('two models agreeing on a bed keep the stronger box and a different item on it', () => {
  const bed = { name: 'Кровать', score: .8, x: .2, y: .4, w: .6, h: .5 };
  const pillow = { ...bed, name: 'Подушка', w: .2, h: .1, score: .6 };
  assert.deepEqual(mergeRoom([{ ...bed, score: .7, x: .25 }, pillow, bed]), [bed, pillow]);
});
