import test from 'node:test';
import assert from 'node:assert/strict';
import { fit, project, stabilize } from './overlay.mjs';

test('camera fills a portrait viewport with a centered crop', () => {
  const view = fit(1280, 720, { x: 0, y: 0, w: 360, h: 720 }, true);
  assert.deepEqual(view, { x: -460, y: 0, w: 1280, h: 720 });
  const box = project({ x: .5, y: .5, w: .125, h: .25 }, view);
  assert.deepEqual(box, { x: 180, y: 360, w: 160, h: 180 });
});

test('letterboxed photos include safe area offsets in the annotation coordinates', () => {
  const view = fit(800, 400, { x: 12, y: 100, w: 360, h: 600 });
  assert.deepEqual(project({ x: .25, y: .5, w: .5, h: .5 }, view),
    { x: 102, y: 400, w: 180, h: 90 });
});

test('tracking matches by position and class, not by order of confidence', () => {
  const cup = { name: 'cup', x: .1, y: .4, w: .2, h: .3, score: .8 };
  const previous = stabilize([cup, { ...cup, x: .6 }]);
  const [right, left] = stabilize([{ ...cup, x: .61 }, { ...cup, x: .12 }], previous);
  assert.ok(right.x > .6 && right.x < .61);
  assert.ok(left.x > .1 && left.x < .12);
  assert.equal(right.color, previous[1].color);
  assert.equal(left.color, previous[0].color);
  assert.equal(stabilize([{ ...cup, name: 'bottle', x: .11 }], previous)[0].x, .11);
  assert.equal(stabilize([{ ...cup, x: .4 }], previous)[0].x, .4);
  assert.deepEqual(stabilize([], previous), []);
});
