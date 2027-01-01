// Demo faces are drawings, not precomputed readings. They are scanned just
// like photos; the reader never receives the time used to draw the hands.
export const examples = [[1, 45], [10, 10], [6, 20], [3, 0]];
const tau = 2 * Math.PI;

export function drawExample(ctx, index) {
  const [h, m] = examples[index];
  ctx.save();
  ctx.scale(ctx.canvas.width / 400, ctx.canvas.height / 400);
  ctx.translate(200, 200);
  const disk = (radius, color) => {
    ctx.beginPath();
    ctx.arc(0, 0, radius, 0, tau);
    ctx.fillStyle = color;
    ctx.fill();
  };
  const gradient = (paint, ...colors) => {
    colors.forEach((c, i) => paint.addColorStop(i / (colors.length - 1), c));
    return paint;
  };
  const metal = gradient(ctx.createLinearGradient(-110, -115, 110, 115),
    '#46486a', '#d4d7ff', '#56558a', '#232036', '#9999c7', '#383651', '#797eaa');
  // Peripheral calibration marks.
  for (let i = 0; i < 180; i++) {
    ctx.fillStyle = i % 45 === 0 ? '#b5fdff' : i % 5 ? '#8486db66' : '#9997fd';
    ctx.fillRect(-.5, -179, 1, i % 45 === 0 ? 10 : i % 5 ? 3 : 6);
    ctx.rotate(tau / 180);
  }
  ctx.shadowColor = '#030213';
  ctx.shadowBlur = 45;
  ctx.shadowOffsetY = 18;
  disk(163, metal);
  ctx.shadowColor = 'transparent';
  disk(161.5, '#15172b');
  disk(159, metal);
  disk(154, '#0d0e1b');
  disk(151, metal);
  disk(150, gradient(ctx.createRadialGradient(0, 0, 0, 0, 0, 150),
    '#333463', '#232449', '#262452', '#171638', '#0e0d25'));
  // Fine radial brushing on the dial.
  for (let i = 0; i < 720; i++) {
    ctx.fillStyle = `rgba(182,190,255,${.025 + .02 * Math.cos(i / 30)})`;
    ctx.fillRect(0, -149, .6, 120);
    ctx.rotate(tau / 720);
  }
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  for (let i = 0; i < 60; i++) {
    const major = i % 5 === 0;
    const cardinal = i % 15 === 0;
    const width = major ? 3.5 : 1.5;
    ctx.fillStyle = cardinal ? '#beefff' : major ? '#edecff' : '#8587b0';
    ctx.fillRect(-width / 2, -142, width, major ? 12 : 6);
    if (major) {
      ctx.save();
      ctx.translate(0, -115);
      ctx.rotate(-tau * i / 60);
      ctx.font = cardinal ? '500 25px Arial' : '20px Arial';
      ctx.fillStyle = cardinal ? '#f9f8ff' : '#c3c3e0';
      ctx.fillText(String(i / 5 || 12), 0, 1);
      ctx.restore();
    }
    ctx.rotate(tau / 60);
  }
  ctx.strokeStyle = '#a2a4eb30';
  ctx.lineWidth = .7;
  ctx.beginPath();
  ctx.arc(0, 0, 93, 0, tau);
  ctx.stroke();
  ctx.lineCap = 'round';
  function hand(angle, length, width, color) {
    ctx.save();
    ctx.rotate(tau * angle / 360);
    ctx.beginPath();
    ctx.moveTo(0, 5);
    ctx.lineTo(0, -length);
    ctx.shadowColor = '#000';
    ctx.shadowBlur = 10;
    ctx.strokeStyle = color;
    ctx.lineWidth = width;
    ctx.stroke();
    ctx.restore();
  }
  hand(h * 30 + m / 2, 69, 10, '#ddd3ff');
  hand(m * 6, 90, 6, '#bbf9ff');
  disk(10, metal);
  disk(8, '#131329');
  disk(4, '#f5f3ff');
  ctx.restore();
}

export function highlight(ctx, result) {
  ctx.clearRect(0, 0, ctx.canvas.width, ctx.canvas.height);
  if (!result) return;
  ctx.save();
  ctx.scale(ctx.canvas.width / 320, ctx.canvas.height / 320);
  ctx.translate(result.x, result.y);
  for (const [hand, color] of [[result.hour, '#bd95ff'], [result.minute, '#55fcff']]) {
    ctx.save();
    ctx.rotate(hand.angle * tau / 360);
    ctx.strokeStyle = color;
    ctx.shadowColor = color;
    ctx.shadowBlur = 20;
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(0, -hand.length * 120);
    ctx.stroke();
    ctx.lineWidth = 1.5;
    ctx.fillStyle = '#1b1d37';
    ctx.beginPath();
    ctx.arc(0, -hand.length * 120, 4, 0, tau);
    ctx.fill();
    ctx.stroke();
    ctx.restore();
  }
  ctx.beginPath();
  ctx.arc(0, 0, 6, 0, tau);
  ctx.fillStyle = '#191831';
  ctx.fill();
  ctx.lineWidth = 1.5;
  ctx.strokeStyle = '#fff';
  ctx.stroke();
  ctx.restore();
}
