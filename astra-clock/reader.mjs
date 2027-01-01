// All distances are relative to the guide radius, angles clockwise from twelve.
const radians = Math.PI / 180;
const wrap = angle => (angle + 360) % 360;
const distance = (a, b) => Math.abs(wrap(a - b + 180) - 180);

// Compare a ray to parallel strips on both sides. A hand should contrast
// with the dial on BOTH sides, continuously, starting near the spindle.
function ray(gray, size, x, y, radius, angle, step) {
  const dx = Math.sin(angle * radians);
  const dy = -Math.cos(angle * radians);
  const offset = Math.round(-dy * radius * .105) + size * Math.round(dx * radius * .105);
  let score = 0, length = 0, misses = 0;
  for (let r = .15; r < .88; r += step) {
    const i = Math.round(x + dx * r * radius) + size * Math.round(y + dy * r * radius);
    const left = gray[i] - gray[i - offset];
    const right = gray[i] - gray[i + offset];
    const contrast = left * right > 0 ? Math.min(Math.abs(left), Math.abs(right)) : 0;
    if (contrast > 24) {
      length = r;
      misses = 0;
      score += Math.min(1, contrast / 80) * step;
    } else if (++misses * step > (r > .45 ? .04 : .075)) {
      // Don't bridge the gap from a short hand into a printed numeral.
      break;
    }
  }
  return { angle: wrap(angle), score, length };
}

function peaks(sample, step) {
  const rays = [];
  for (let a = 0; a < 360; a += step) rays.push(sample(a));
  rays.sort((a, b) => b.score - a.score);
  const best = [];
  for (const r of rays) {
    if (r.score < .17 || best.length === 4) break;
    if (best.every(other => distance(other.angle, r.angle) > 14)) best.push(r);
  }
  return best;
}

// A weighted average over the shaft avoids picking an arbitrary edge
// of a broad hand. Width helps reject thin second hands.
function refine(sample, peak) {
  let weight = 0, sum = 0;
  const lengths = [];
  for (let d = -8; d <= 8; d += .5) {
    const ray = sample(peak.angle + d);
    const w = ray.score ** 2;
    if (ray.score >= peak.score * .5) lengths.push(ray.length);
    weight += w;
    sum += w * d;
  }
  // A thin second hand can extend a single ray beyond the hour hand.
  lengths.sort((a, b) => b - a);
  const length = lengths[Math.floor(lengths.length * .3)];
  return { ...peak, angle: wrap(peak.angle + sum / weight), length, width: weight / peak.score ** 2 };
}

function interpret(hands) {
  const choices = [];
  for (const minute of hands) {
    for (const hour of hands) {
      if (distance(hour.angle, minute.angle) < 15 || minute.length < .52 || hour.length < .36) continue;
      if (hour.score < .23 || minute.score < .28) continue;
      const minutes = Math.round(minute.angle / 6) % 60;
      const hours = Math.round((hour.angle - minutes / 2) / 30);
      const error = distance(hour.angle, hours * 30 + minutes / 2);
      if (error > 9 || hour.length > minute.length + .055) continue;
      const score = minute.score + hour.score + (minute.length - hour.length) * .7
        + .015 * (Math.min(minute.width, 10) + Math.min(hour.width, 14)) - error * .027;
      choices.push({ hours: hours || 12, minutes, hour, minute, score });
    }
  }
  choices.sort((a, b) => b.score - a.score);
  if (!choices.length || choices[0].score < .65) return null;
  if (choices.length > 1 && choices[0].score - choices[1].score < .06) return null;
  return choices[0];
}

// Square RGBA frame. The caller places a face upright within the guide.
export function readClock({ data, width: size, height }, radius) {
  if (size !== height || radius < 40 || radius > size * .46) return null;
  const gray = new Uint8Array(size * size);
  for (let i = 0; i < gray.length; i++) {
    const j = i * 4;
    gray[i] = (data[j] * 2 + data[j + 1] * 5 + data[j + 2]) / 8;
  }
  // Search around the guide center, preferring the intersection of two
  // long, high-contrast shafts. Then resample only that hub at high resolution.
  let best = 0, x, y;
  for (let u = -3; u <= 3; u++) {
    for (let v = -3; v <= 3; v++) {
      const cx = size / 2 + u * radius * .03;
      const cy = size / 2 + v * radius * .03;
      const pair = peaks(a => ray(gray, size, cx, cy, radius, a, .04), 2);
      if (pair.length < 2) continue;
      // Reward support on either side of the peak: otherwise starting
      // behind the hub artificially lengthens both hands.
      let score = -Math.hypot(u, v) * .06;
      for (const p of pair.slice(0, 2)) {
        const side = d => ray(gray, size, cx, cy, radius, p.angle + d, .04).score;
        score += Math.min(.48, p.score) + .15 * Math.min(side(-3), side(3));
      }
      if (score > best) {
        best = score;
        x = cx;
        y = cy;
      }
    }
  }
  if (!best) return null;
  const sample = a => ray(gray, size, x, y, radius, a, .015);
  const hands = peaks(sample, .5).map(peak => refine(sample, peak));
  const result = interpret(hands);
  return result && { ...result, x, y };
}
