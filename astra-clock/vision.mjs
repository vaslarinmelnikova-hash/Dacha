import { leaveClock } from './app.mjs';
import { createEngine } from './engine.mjs';
import { createAssistant } from './assistant.mjs';
import { drawScene, fit, stabilize } from './overlay.mjs';
import coffee from './coffee.jpg';
import workspace from './workspace.jpg';
import cafe from './cafe.jpg';
import livingRoom from './living-room.jpg';
import noticeBoard from './notice-board.svg?url&no-inline';

const $ = selector => document.querySelector(selector);
const screen = $('#vision');
const scene = $('#scene');
const video = $('#scene video');
const still = $('#still').getContext('2d');
const marks = $('#marks').getContext('2d');
const sample = document.createElement('canvas').getContext('2d');
const examples = [coffee, workspace, cafe, livingRoom, noticeBoard];
const layers = { objects: true, hands: true };
let example = innerWidth > innerHeight ? 1 : 0;
let facing = 'environment';
let engine, ready = false, busy = false, failed = false;
let source, result, notice = '', generation = 0, inputId = 0, timer;
let room, roomLoaded = false;
const assistant = createAssistant({
  paint,
  live: () => screen.dataset.input === 'live',
  hands: () => layers.hands,
  enable: key => { if (!layers[key]) $(`#${key}`).click(); },
  camera: openCamera,
  boxes: () => room ? room.boxes : result?.boxes,
  room: () => !!room,
  scanRoom: () => { if (!room) $('#room').click(); },
  cancelScan: () => { if (room?.worker) $('#room').click(); },
  snapshot() {
    if (!source && screen.dataset.input === 'live') freeze();
    if (!source) return;
    if (room?.worker) $('#room').click();
    const canvas = document.createElement('canvas');
    capture(canvas.getContext('2d'), Math.min(2200, Math.max(1200, source.width, source.height)));
    return canvas;
  },
});

function layout() {
  const { width: w, height: h } = scene.getBoundingClientRect();
  const viewport = { x: 0, y: 0, w, h };
  const top = screen.classList.contains('focus') ? 12 : $('#vision header').getBoundingClientRect().bottom + 16;
  const controls = $('#vision-controls').getBoundingClientRect();
  const side = w > h && h <= 580;
  const bottom = (side ? h : controls.top) - 12;
  const safe = { x: 12, y: top, w: (side ? controls.left : w) - 24, h: Math.max(48, bottom - top) };
  let view = viewport;
  if (source) {
    const ratio = source.width / source.height;
    const full = !room && screen.dataset.input === 'demo' && Math.abs(Math.log(ratio / (w / h))) < .55;
    view = fit(source.width, source.height, full ? viewport : safe, full);
  }
  return { viewport, safe, view };
}

function resizeCanvas(ctx, { w, h }) {
  const scale = Math.min(window.devicePixelRatio, 2);
  const width = Math.round(w * scale), height = Math.round(h * scale);
  if (ctx.canvas.width !== width || ctx.canvas.height !== height) {
    ctx.canvas.width = width;
    ctx.canvas.height = height;
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
  }
  ctx.clearRect(0, 0, w, h);
}

function paint() {
  if (screen.hidden) return;
  const { viewport, safe, view } = layout();
  if (source) {
    resizeCanvas(still, viewport);
    still.drawImage(source, view.x, view.y, view.w, view.h);
  }
  resizeCanvas(marks, viewport);
  const frame = room ? { boxes: room.selection, palms: [] } : result;
  if (frame) drawScene(marks, assistant.filter(frame), view, safe);
}

function render() {
  const live = screen.dataset.input === 'live';
  const loading = screen.dataset.input === 'loading';
  const count = result ? result.boxes.length + result.palms.length : 0;
  const summary = room ? room.names.join(', ') :
    result ? `Предметы: ${result.boxes.length}. Руки: ${result.palms.length}.` : '';
  if ($('#detected').textContent !== summary) $('#detected').textContent = summary;
  $('#objects span').textContent = result && layers.objects ? result.boxes.length : '–';
  $('#hands span').textContent = result && layers.hands ? result.palms.length : '–';
  $('#examples').hidden = live;
  $('#flip').hidden = !live;
  $('#start').disabled = loading;
  $('#start span').textContent = live ? 'Стоп-кадр' : loading ? 'Подключение…' : 'Открыть камеру';
  $('#start use').setAttribute('href', live ? '#i-pause' : '#i-camera');
  $('#retry').hidden = !failed || !!room;
  $('.layers').hidden = !!room;
  $('#room').disabled = !source && !live;
  $('#room span').textContent = room ? (room.worker ? 'Отменить анализ' : 'Закрыть анализ') : 'Анализ комнаты';
  $('#room small').hidden = !!room || roomLoaded;
  $('#room-results').hidden = !room?.names.length;
  scene.classList.toggle('busy', room ? !!room.worker : !result && !failed && (layers.objects || layers.hands));
  let text = notice;
  if (room) text = room.status;
  else if (failed) text = 'Не удалось запустить распознавание. Проверь интернет и поддержку WebGL.';
  else if (!text && !layers.hands && !layers.objects) text = 'Включи слой «Предметы» или «Руки»';
  else if (!text && !ready) text = 'Загружаю модели зрения…';
  else if (!text && result && !count) text = live ? 'Ищу в кадре…' : 'В выбранных слоях ничего не найдено';
  if ($('#notice').textContent !== text) $('#notice').textContent = text;
  paint();
}

// The sample uses exactly the crop visible in the full-viewport video,
// including front camera mirroring. Photos are analyzed without clipping.
function capture(ctx, limit) {
  const width = source ? source.width : scene.clientWidth;
  const height = source ? source.height : scene.clientHeight;
  const scale = limit / Math.max(width, height);
  ctx.canvas.width = Math.max(1, Math.round(width * scale));
  ctx.canvas.height = Math.max(1, Math.round(height * scale));
  const w = ctx.canvas.width, h = ctx.canvas.height;
  if (source) {
    ctx.drawImage(source, 0, 0, w, h);
  } else {
    const dst = fit(video.videoWidth, video.videoHeight, { x: 0, y: 0, w, h }, true);
    if (scene.classList.contains('mirror')) ctx.setTransform(-1, 0, 0, 1, w, 0);
    ctx.drawImage(video, dst.x, dst.y, dst.w, dst.h);
  }
}

function schedule(delay = 0) {
  clearTimeout(timer);
  if (screen.hidden || document.hidden || busy || !ready || failed || room) return;
  if (!source && screen.dataset.input !== 'live') return;
  if (!layers.objects && !layers.hands) return;
  timer = setTimeout(analyze, delay);
}

async function analyze() {
  if (!source && (video.readyState < 2 || !video.videoWidth)) return schedule(80);
  const id = generation;
  const start = performance.now();
  busy = true;
  try {
    capture(sample, 720);
    const next = await engine.detect(sample.canvas, { ...layers, live: !source });
    if (id === generation) {
      if (!source) next.boxes = stabilize(next.boxes, result?.boxes);
      result = next;
      assistant.onFrame(next.palms);
      render();
    }
  } catch (error) {
    if (id === generation) fail(error);
  } finally {
    busy = false;
    if (id !== generation || !source) schedule(Math.max(0, 85 - (performance.now() - start)));
  }
}

function fail(error) {
  console.error('ASTRA Vision:', error);
  failed = true;
  ready = false;
  result = null;
  engine.close();
  engine = null;
  render();
}

async function load() {
  failed = false;
  const instance = createEngine();
  engine = instance;
  render();
  try {
    await instance.start();
    if (instance !== engine) return;
    ready = true;
    render();
    schedule();
  } catch (error) {
    if (instance === engine) fail(error);
  }
}

function clearInput() {
  assistant.reset();
  closeRoom();
  generation++;
  inputId++;
  clearTimeout(timer);
  video.srcObject?.getTracks().forEach(track => track.stop());
  video.srcObject = null;
  still.canvas.hidden = true;
  scene.classList.remove('mirror');
  scene.style.removeProperty('--photo');
  source = result = null;
  notice = '';
}

function showImage(image, type, message = '') {
  clearInput();
  source = image;
  screen.dataset.input = type;
  notice = message;
  still.canvas.hidden = false;
  if (type === 'demo') scene.style.setProperty('--photo', `url("${examples[example]}")`);
  render();
  schedule();
}

async function openImage(url, isDemo, message = '') {
  if (screen.dataset.input === 'loading') {
    clearInput();
    screen.dataset.input = 'photo';
  }
  const id = ++inputId;
  const image = new Image();
  image.src = url;
  try {
    await image.decode();
    if (id === inputId) showImage(image, isDemo ? 'demo' : 'photo', message);
  } catch {
    if (id !== inputId) return;
    closeRoom();
    notice = 'Не удалось открыть снимок. Попробуй JPEG или PNG.';
    render();
  } finally {
    if (!isDemo) URL.revokeObjectURL(url);
  }
}

function demo(message) {
  clearInput();
  screen.dataset.input = 'demo';
  render();
  openImage(examples[example], true, message);
}

async function openCamera() {
  if (!navigator.mediaDevices?.getUserMedia) {
    notice = 'Нет доступа к видеопотоку. Открой страницу по HTTPS или выбери снимок.';
    render();
    return;
  }
  clearInput();
  const id = inputId;
  screen.dataset.input = 'loading';
  render();
  try {
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: false, video: { facingMode: { ideal: facing }, width: { ideal: 1280 } },
    });
    if (id !== inputId) {
      stream.getTracks().forEach(track => track.stop());
      return;
    }
    video.srcObject = stream;
    await video.play();
    if (id !== inputId) return;
    const track = stream.getVideoTracks()[0];
    scene.classList.toggle('mirror', (track.getSettings().facingMode || facing) === 'user');
    track.onended = () => { if (video.srcObject === stream) demo('Камера отключена.'); };
    screen.dataset.input = 'live';
    render();
    schedule();
  } catch (error) {
    if (id === inputId) demo(error.name === 'NotAllowedError'
      ? 'Разреши доступ к камере в браузере или выбери фото.'
      : 'Камера недоступна. Можно выбрать фото из галереи.');
  }
}

function freeze() {
  if (video.readyState < 2) return;
  const snapshot = document.createElement('canvas');
  capture(snapshot.getContext('2d'), 1440);
  showImage(snapshot, 'frozen');
}

function closeRoom() {
  room?.worker?.terminate();
  room = null;
  $('#room-results').replaceChildren();
}

function roomPixels(image) {
  const ctx = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
  function resize(size, w = size, h = size) {
    ctx.canvas.width = ctx.canvas.height = size;
    ctx.imageSmoothingQuality = 'high';
    ctx.fillStyle = '#cdcdcd';
    ctx.fillRect(0, 0, size, size);
    ctx.drawImage(image, Math.floor((size - w) / 2), Math.floor((size - h) / 2), w, h);
    return ctx.getImageData(0, 0, size, size);
  }
  const scale = 256 / Math.max(image.width, image.height);
  const w = Math.max(1, Math.round(image.width * scale)), h = Math.max(1, Math.round(image.height * scale));
  const crop = { x: Math.floor((640 - w) / 2) / 640, y: Math.floor((640 - h) / 2) / 640, w: w / 640, h: h / 640 };
  return { room: resize(512), detail: resize(640), inset: resize(640, w, h), crop };
}

function finishRoom({ boxes = [], failures = 2 }) {
  room.worker?.terminate();
  room.worker = null;
  room.boxes = boxes;
  if (!failures) roomLoaded = true;
  room.status = failures === 2 ? 'Анализ не запустился. Проверь интернет и попробуй ещё раз.' :
    failures ? 'Сработала только одна модель. Результат может быть неполным.' :
    boxes.length ? '' : 'Не удалось разобрать интерьер. Попробуй снять комнату целиком.';
  const results = $('#room-results');
  room.names = [...new Set(boxes.map(box => box.name))];
  for (const name of room.names) {
    const matches = boxes.filter(box => box.name === name);
    const button = document.createElement('button');
    button.textContent = name + (matches[0].score < .5 ? '?' : '');
    button.setAttribute('aria-pressed', 'false');
    button.onclick = () => {
      assistant.stopSearch();
      results.querySelector('[aria-pressed=true]')?.setAttribute('aria-pressed', 'false');
      button.setAttribute('aria-pressed', 'true');
      room.selection = matches;
      paint();
    };
    results.append(button);
  }
  render();
  if ($('#search-status').hidden) results.firstElementChild?.click();
  else { assistant.update(); paint(); }
}

$('#room').onclick = () => {
  assistant.stopSearch();
  if (room) {
    closeRoom();
    render();
    if (!result) schedule();
    return;
  }
  if (!source) freeze();
  if (!source) return;
  generation++;
  clearTimeout(timer);
  room = { names: [], selection: [], status: roomLoaded ? 'Разбираю интерьер…' : 'Загружаю модели и разбираю интерьер…' };
  try {
    const worker = new Worker(new URL('./room.worker.mjs', import.meta.url), { type: 'module' });
    room.worker = worker;
    worker.onmessage = ({ data }) => {
      if (room?.worker !== worker) return;
      if (!data.status) return finishRoom(data);
      room.status = data.status;
      render();
    };
    worker.onerror = () => { if (room?.worker === worker) finishRoom({}); };
    const pixels = roomPixels(source);
    worker.postMessage(pixels, [pixels.room.data.buffer, pixels.detail.data.buffer, pixels.inset.data.buffer]);
    render();
  } catch {
    finishRoom({});
  }
};
$('#start').onclick = () => screen.dataset.input === 'live' ? freeze() : openCamera();
$('#flip').onclick = () => {
  facing = facing === 'environment' ? 'user' : 'environment';
  openCamera();
};
$('#gallery').onclick = () => $('#scene-file').click();
$('#scene-file').onchange = event => {
  const file = event.target.files[0];
  if (file) openImage(URL.createObjectURL(file), false);
  event.target.value = '';
};
$('#examples').onclick = () => {
  if (screen.dataset.input === 'demo') example = (example + 1) % examples.length;
  demo();
};
$('#guide').onclick = () => $('#vision-help').showModal();
$('#retry').onclick = load;
for (const key of Object.keys(layers)) {
  const toggle = $(`#${key}`);
  toggle.onclick = () => {
    if (key === 'objects') assistant.stopSearch();
    layers[key] = !layers[key];
    toggle.setAttribute('aria-pressed', String(layers[key]));
    generation++;
    result = null;
    notice = '';
    render();
    schedule();
  };
}

function focusMode(enabled) {
  screen.classList.toggle('focus', enabled);
  $('#expand').setAttribute('aria-pressed', String(enabled));
  $('#expand').title = enabled ? 'Вернуть управление' : 'На весь экран';
  $('#expand').setAttribute('aria-label', $('#expand').title);
  paint();
}
$('#expand').onclick = async () => {
  const enable = !screen.classList.contains('focus');
  focusMode(enable);
  // iPhone Safari can fill the visible viewport without the Fullscreen API.
  if (enable && document.fullscreenEnabled) await document.documentElement.requestFullscreen().catch(() => {});
  if (!enable && document.fullscreenElement) await document.exitFullscreen();
};
document.addEventListener('fullscreenchange', () => { if (!document.fullscreenElement) focusMode(false); });

function switchMode() {
  const clock = location.hash === '#clock';
  if (clock === screen.hidden && (clock || engine)) return;
  screen.hidden = clock;
  $('#clock').hidden = !clock;
  if (clock) {
    screen.dataset.input = '';
    clearInput();
    engine?.close();
    engine = null;
    ready = false;
  } else {
    leaveClock();
    demo();
    load();
  }
}
$('#to-clock').onclick = () => { location.hash = 'clock'; };
$('#to-vision').onclick = () => { location.hash = 'vision'; };
window.addEventListener('hashchange', switchMode);
window.addEventListener('resize', () => {
  if (screen.dataset.input === 'live') {
    generation++;
    result = null;
    schedule();
  }
  paint();
});
function suspend() {
  assistant.suspend();
  clearTimeout(timer);
  if (['live', 'loading'].includes(screen.dataset.input)) demo('Камера остановлена.');
}
window.addEventListener('pagehide', suspend);
document.addEventListener('visibilitychange', () => document.hidden ? suspend() : schedule());
switchMode();
