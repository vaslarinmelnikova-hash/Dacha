import { classifyGesture, createGestureGate, matchesObject, parseCommand } from './commands.mjs';
import { canListen, listen, silence, speak, stopListening } from './speech.mjs';
import { labels } from './overlay.mjs';
import { roomLabels } from './room.mjs';
import { openDocument, closeDocument } from './document.mjs';

const $ = selector => document.querySelector(selector);
const panel = $('#assistant-panel');
const mic = $('#listen');
const input = $('#command input');
const answer = $('#answer');
const status = $('#search-status');
const hand = $('#gesture-status');
const nameOf = box => labels[box.name] || box.name;
const position = box => {
  const x = box.x + box.w / 2, y = box.y + box.h / 2;
  const horizontal = x < .36 ? 'слева' : x > .64 ? 'справа' : 'по центру';
  return horizontal + (y < .33 ? ' вверху' : y > .67 ? ' внизу' : '');
};

export function createAssistant(vision) {
  let query = '', announced = false, lastAnswer = '', dismissTimer;
  let gestures = false, gate = createGestureGate();

  function hideAnswer() {
    silence();
    clearTimeout(dismissTimer);
    answer.hidden = true;
  }

  function say(message) {
    hideAnswer();
    lastAnswer = message;
    answer.hidden = false;
    $('#answer span').textContent = message;
    speak(message, 'ru', () => {});
    dismissTimer = setTimeout(() => { answer.hidden = true; vision.paint(); }, 8000);
    vision.paint();
  }

  function stopSearch() {
    query = '';
    announced = false;
    status.hidden = true;
    hideAnswer();
  }

  function find(term) {
    const matches = name => matchesObject(term, name);
    const liveLabel = Object.values(labels).find(matches);
    const interior = [...roomLabels].find(matches);
    if (!liveLabel && !interior) return say(`Не знаю предмет «${term}». Попробуй «чашка» или «телефон».`);
    if (!liveLabel && !vision.room()) vision.scanRoom();
    if (!liveLabel && !vision.room()) return say('Дождись камеры или выбери фото комнаты.');
    if (vision.room() && !interior) return say('Закрой анализ комнаты и повтори поиск в обычном режиме.');
    if (!vision.room()) vision.enable('objects');
    query = interior || liveLabel;
    update();
    vision.paint();
  }

  function matches(boxes) {
    return boxes.filter(box => matchesObject(query, nameOf(box)));
  }

  function update() {
    if (!query) return;
    const boxes = vision.boxes();
    const found = matches(boxes || []);
    const where = found.length ? `${found[0].score < .5 ? 'Возможно, ' : ''}${nameOf(found[0])} — ${position(found[0])}` : '';
    const waiting = !boxes || vision.live();
    const message = where || (waiting ? `Ищу: ${query}` : `Не вижу: ${query}`);
    status.hidden = false;
    if ($('#search-status span').textContent !== message) $('#search-status span').textContent = message;
    if (!announced && (where || !waiting)) {
      announced = true;
      lastAnswer = message;
      speak(message, 'ru', () => {});
    }
  }

  function describe() {
    const boxes = vision.boxes();
    if (!boxes) return say('Кадр ещё не готов. Попробуй снова.');
    const seen = new Map();
    for (const box of boxes) {
      const name = nameOf(box);
      if (!seen.has(name)) seen.set(name, `${box.score < .5 ? 'возможно, ' : ''}${name} ${position(box)}`);
    }
    say(seen.size ? [...seen.values()].slice(0, 6).join('. ') : 'Пока не вижу знакомых предметов.');
  }

  function prompt(message, hint) {
    mic.setAttribute('aria-pressed', 'false');
    $('#prompt').textContent = message;
    $('#voice-hint').textContent = hint;
  }

  function welcome() {
    prompt(canListen ? 'Нажми и скажи команду' : 'Введи команду или выбери действие',
      canListen ? 'Например: «Астра, найди телефон»' : 'В этом браузере нет голосового ввода');
  }

  function closePanel() {
    stopListening();
    panel.close();
  }

  function execute({ action, query: term }, spoken = false) {
    stopListening();
    if (action === 'find' && !term) {
      const text = input.value.trim();
      if (text) return execute({ action, query: parseCommand(text).query || text });
      prompt('Что найти?', 'Напиши название или скажи «Найди чашку»');
      input.focus();
      return;
    }
    if (action === 'help' || action === 'unknown') {
      prompt(action === 'help' ? 'Что я умею' : 'Не поняла команду', 'Скажи «Что в кадре?», «Найди телефон», «Прочитай текст» или «Переведи».');
      return;
    }
    closePanel();
    stopSearch();
    vision.paint();
    switch (action) {
      case 'read':
      case 'translate': {
        const canvas = vision.snapshot();
        if (!canvas) return say('Выбери снимок или дождись камеры.');
        return openDocument(canvas, action === 'translate', spoken);
      }
      case 'find': return find(term);
      case 'describe': return describe();
      case 'camera': return vision.camera();
      case 'room': return vision.scanRoom();
      case 'repeat': return say(lastAnswer || 'Пока нечего повторять.');
      case 'stop': return vision.cancelScan();
    }
  }

  $('#assistant').onclick = () => {
    hideAnswer();
    input.value = '';
    welcome();
    panel.showModal();
  };
  $('#assistant-panel .dismiss').onclick = closePanel;
  panel.oncancel = closePanel;
  mic.disabled = !canListen;
  mic.onclick = () => {
    if (mic.getAttribute('aria-pressed') === 'true') {
      stopListening();
      return welcome();
    }
    prompt('Слушаю…', 'Скажи одну команду или нажми ещё раз для отмены');
    mic.setAttribute('aria-pressed', 'true');
    listen(text => {
      input.value = text;
      execute(parseCommand(text), true);
    }, message => prompt(message, 'Можно ввести команду ниже'));
  };
  $('#command').onsubmit = event => {
    event.preventDefault();
    const text = input.value.trim();
    if (!text) return;
    const command = parseCommand(text);
    execute(command.action === 'unknown' ? { action: 'find', query: text } : command);
  };
  for (const button of panel.querySelectorAll('[data-action]')) {
    button.onclick = () => execute({ action: button.dataset.action });
  }
  function toggleGestures() {
    gestures = !gestures;
    gate = createGestureGate();
    if (gestures) vision.enable('hands');
    $('#gestures').setAttribute('aria-pressed', String(gestures));
    $('#gesture-hint').hidden = !gestures;
    hand.hidden = !gestures || !vision.live();
    $('#gesture-status span').textContent = 'Жесты';
  }
  hand.onclick = $('#gestures').onclick = toggleGestures;
  status.onclick = () => { stopSearch(); vision.paint(); };
  answer.onclick = () => { hideAnswer(); vision.paint(); };

  function onFrame(palms) {
    update();
    hand.hidden = !gestures || !vision.live() || !vision.hands();
    if (hand.hidden) return;
    if (document.querySelector('dialog[open]')) {
      gate = createGestureGate();
      return;
    }
    const pose = palms.length === 1 ? classifyGesture(palms[0]) : null;
    const titles = { palm: 'Что в кадре?', victory: 'Читать текст', fist: 'Стоп' };
    const title = titles[pose] || 'Жесты';
    if ($('#gesture-status span').textContent !== title) $('#gesture-status span').textContent = title;
    hand.classList.toggle('active', !!pose);
    const triggered = gate(pose, performance.now());
    if (triggered) execute({ action: { palm: 'describe', victory: 'read', fist: 'stop' }[triggered] }, true);
  }

  function reset() {
    closePanel();
    closeDocument();
    stopSearch();
    lastAnswer = '';
    hand.hidden = true;
    gate = createGestureGate();
  }

  return {
    reset, onFrame, update, stopSearch,
    filter: frame => query ? { boxes: matches(vision.boxes() || []), palms: [] } : frame,
    suspend() {
      stopListening();
      silence();
      welcome();
    },
  };
}
