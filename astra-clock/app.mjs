import { readClock } from './reader.mjs';
import { drawExample, examples, highlight } from './dial.mjs';

const $ = selector => document.querySelector(selector);
const frame = $('#frame');
const ctx = frame.getContext('2d');
const overlay = $('#overlay').getContext('2d');
const sample = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
sample.canvas.width = sample.canvas.height = 320;
const video = $('#scanner video');
const camera = $('#camera');
const zoom = $('#zoom input');
const speak = $('#speak');
const size = frame.width;
const half = size / 2;
const pad = n => String(n).padStart(2, '0');
const pointers = new Map();
let example = 0;
let mode, photo, redraw, lastRead, request = 0;
let x = 0, y = 0, scale = 1;

function sayTime(hours, minutes) {
  const names = ['двенадцать', 'час', 'два', 'три', 'четыре', 'пять', 'шесть',
    'семь', 'восемь', 'девять', 'десять', 'одиннадцать'];
  const next = names[(hours + 1) % 12];
  if (minutes === 45) return `Без пятнадцати ${next}`;
  if (minutes === 50) return `Без десяти ${next}`;
  if (minutes === 55) return `Без пяти ${next}`;
  const hour = hours === 1 ? 'Час' : `${hours} ${hours < 5 ? 'часа' : 'часов'}`;
  if (!minutes) return `${hour} ровно`;
  const units = minutes % 10;
  const word = minutes >= 11 && minutes <= 14 ? 'минут' :
    units === 1 ? 'минута' : units >= 2 && units <= 4 ? 'минуты' : 'минут';
  return `${hour} ${minutes} ${word}`;
}

function display(result) {
  highlight(overlay, result);
  document.body.classList.toggle('read', !!result);
  speak.hidden = !result;
  const status = result ? (mode === 'demo' ? 'Время на примере' : 'Время на часах') :
    mode === 'loading' ? 'Подключаю камеру…' : 'Ищу стрелки';
  if ($('#status').textContent !== status) $('#status').textContent = status;
  const time = result ? [pad(result.hours), pad(result.minutes)] : ['– –', '– –'];
  if ($('#time').textContent !== time.join(':')) {
    const colon = document.createElement('span');
    colon.textContent = ':';
    $('#time').replaceChildren(time[0], colon, time[1]);
  }
  if (result) {
    const phrase = sayTime(result.hours, result.minutes);
    if (speak.textContent !== phrase) {
      $('#speak span').textContent = phrase;
      speak.setAttribute('aria-label', `Озвучить: ${phrase}`);
    }
  }
  $('#tip').textContent = result || mode === 'loading' ? '' :
    mode === 'photo' ? 'Двигай и масштабируй фото. Совмести центр и круг, «12» — сверху.' :
    'Помести циферблат в круг, отметкой «12» вверх. Держи телефон прямо.';
}

function analyze() {
  sample.drawImage(frame, 0, 0, 320, 320);
  display(readClock(sample.getImageData(0, 0, 320, 320), 120));
}

function setMode(next) {
  request++;
  cancelAnimationFrame(redraw);
  pointers.clear();
  window.speechSynthesis?.cancel();
  if (next !== 'live') {
    video.srcObject?.getTracks().forEach(track => track.stop());
    video.srcObject = null;
  }
  mode = next;
  document.body.dataset.mode = mode;
  $('#zoom').hidden = mode !== 'photo';
  camera.disabled = mode === 'loading';
  $('#camera span').textContent = mode === 'live' ? 'Зафиксировать кадр' : 'Открыть камеру';
  $('#camera use').setAttribute('href', mode === 'live' ? '#i-scan' : '#i-camera');
  $('#demo').setAttribute('aria-label', mode === 'demo' ? 'Демо: сменить пример' : 'Вернуться к демо');
  photo = null;
  ctx.clearRect(0, 0, size, size);
  display(null);
}

function demo(message = '') {
  setMode('demo');
  drawExample(ctx, example);
  analyze();
  $('#scanner').classList.add('scanning');
  $('#tip').textContent = message;
}

$('#scanner').addEventListener('animationend', () => $('#scanner').classList.remove('scanning'));
$('#demo').onclick = () => {
  if (mode === 'demo') example = (example + 1) % examples.length;
  demo();
};
$('#help').onclick = () => $('#clock-help').showModal();

function liveFrame(now) {
  if (mode !== 'live') return;
  if (video.readyState >= 2) {
    const { videoWidth: w, videoHeight: h } = video;
    const side = Math.min(w, h);
    ctx.drawImage(video, (w - side) / 2, (h - side) / 2, side, side, 0, 0, size, size);
    if (now - lastRead > 250) {
      lastRead = now;
      analyze();
    }
  }
  redraw = requestAnimationFrame(liveFrame);
}

camera.onclick = async () => {
  if (mode === 'live') {
    const snapshot = document.createElement('canvas');
    snapshot.width = snapshot.height = size;
    snapshot.getContext('2d').drawImage(frame, 0, 0);
    openPhoto(snapshot);
    return;
  }
  if (!navigator.mediaDevices?.getUserMedia) {
    $('#tip').textContent = 'Для видеопотока нужен HTTPS. Можно считать время со снимка.';
    $('#capture').click();
    return;
  }
  setMode('loading');
  const id = request;
  try {
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: false,
      video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 } },
    });
    if (id !== request) {
      stream.getTracks().forEach(track => track.stop());
      return;
    }
    video.srcObject = stream;
    await video.play();
    if (id !== request) return;
    setMode('live');
    stream.getVideoTracks()[0].onended = () => {
      if (video.srcObject === stream) demo('Камера отключена. Открой её снова или выбери фото.');
    };
    lastRead = -Infinity;
    redraw = requestAnimationFrame(liveFrame);
  } catch (error) {
    if (id === request) demo(error.name === 'NotAllowedError' ?
      'Нет доступа к камере. Разреши доступ в браузере или выбери фото.' :
      'Камера недоступна. Попробуй выбрать фото.');
  }
};

function stopCamera() {
  if (mode === 'live' || mode === 'loading') demo('Камера остановлена.');
}
export function leaveClock() {
  request++;
  stopCamera();
  window.speechSynthesis?.cancel();
}
window.addEventListener('pagehide', stopCamera);
document.addEventListener('visibilitychange', () => { if (document.hidden) stopCamera(); });

function renderPhoto() {
  const w = photo.width * scale;
  const h = photo.height * scale;
  x = Math.max(-w / 2, Math.min(w / 2, x));
  y = Math.max(-h / 2, Math.min(h / 2, y));
  ctx.clearRect(0, 0, size, size);
  ctx.drawImage(photo, half + x - w / 2, half + y - h / 2, w, h);
  analyze();
}

function openPhoto(image) {
  setMode('photo');
  photo = image;
  scale = size / Math.min(image.width, image.height);
  x = y = 0;
  zoom.value = 0;
  renderPhoto();
}

$('#upload').onclick = () => $('#file').click();
$('#capture').onchange = $('#file').onchange = async event => {
  const file = event.target.files[0];
  if (!file) return;
  event.target.value = '';
  if (mode === 'loading') stopCamera();
  const id = ++request;
  const image = new Image();
  image.src = URL.createObjectURL(file);
  try {
    await image.decode();
    if (id === request) openPhoto(image);
  } catch {
    if (id === request) demo('Не удалось открыть фото. Попробуй JPEG или PNG.');
  } finally {
    URL.revokeObjectURL(image.src);
  }
};

function move(factor, fromX = 0, fromY = 0, toX = fromX, toY = fromY) {
  const base = size / Math.min(photo.width, photo.height);
  const next = Math.min(base * 16, Math.max(base / 2, scale * factor));
  x = (x - fromX) * next / scale + toX;
  y = (y - fromY) * next / scale + toY;
  scale = next;
  zoom.value = Math.log2(scale / base);
  cancelAnimationFrame(redraw);
  redraw = requestAnimationFrame(renderPhoto);
}
zoom.oninput = () => move(2 ** zoom.value * size / Math.min(photo.width, photo.height) / scale);
$('#larger').onclick = () => move(1.2);
$('#smaller').onclick = () => move(1 / 1.2);
function point(event) {
  const rect = frame.getBoundingClientRect();
  return {
    x: (event.clientX - rect.left) * size / rect.width - half,
    y: (event.clientY - rect.top) * size / rect.height - half,
  };
}
function gesture() {
  const [a, b = a] = pointers.values();
  return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, span: Math.max(1, Math.hypot(a.x - b.x, a.y - b.y)) };
}
frame.onpointerdown = event => {
  if (mode !== 'photo' || pointers.size >= 2) return;
  frame.setPointerCapture(event.pointerId);
  pointers.set(event.pointerId, point(event));
};
frame.onpointermove = event => {
  if (!pointers.has(event.pointerId)) return;
  const from = gesture();
  pointers.set(event.pointerId, point(event));
  const to = gesture();
  move(to.span / from.span, from.x, from.y, to.x, to.y);
};
frame.onlostpointercapture = event => pointers.delete(event.pointerId);
frame.onwheel = event => {
  if (mode !== 'photo') return;
  event.preventDefault();
  const p = point(event);
  move(Math.exp(-event.deltaY * .002), p.x, p.y);
};

speak.onclick = () => {
  const synth = window.speechSynthesis;
  const unavailable = () => {
    speak.classList.remove('playing');
    $('#tip').textContent = 'Озвучивание недоступно. Проверь русский голос в настройках устройства.';
  };
  if (!synth) return unavailable();
  synth.cancel();
  const speech = new SpeechSynthesisUtterance(speak.textContent);
  speech.lang = 'ru-RU';
  speech.onstart = () => speak.classList.add('playing');
  speech.onend = () => speak.classList.remove('playing');
  speech.onerror = e => {
    if (!['canceled', 'interrupted'].includes(e.error)) unavailable();
    else speak.classList.remove('playing');
  };
  synth.speak(speech);
};

demo();
