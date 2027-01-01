import { recognizeText } from './ocr.mjs';
import { languageOf, translate } from './translate.mjs';
import { canListen, listen, silence, speak, stopListening } from './speech.mjs';
import { parseCommand } from './commands.mjs';

const reader = document.querySelector('#reader');
const $ = selector => reader.querySelector(selector);
const text = $('#document-text');
const note = $('#reading-note');
const voice = $('#read-aloud');
const mic = $('#reader-mic');
mic.hidden = !canListen;
let controller, from, original, translation, readingAloud = false;

function updateControls() {
  const empty = !text.value.trim();
  voice.disabled = $('#copy-text').disabled = empty;
  $('#translated').disabled = empty;
  $('#direction').textContent = from === 'ru' ? 'RU → EN' : 'EN → RU';
}

function show(translated, message = '') {
  mic.disabled = false;
  $('#reading').hidden = true;
  text.hidden = $('.reader-tools').hidden = false;
  text.readOnly = translated;
  text.value = translated ? translation : original;
  text.lang = translated ? (from === 'ru' ? 'en' : 'ru') : from;
  text.scrollTop = 0;
  note.textContent = message;
  $('#original').disabled = false;
  $('#original').setAttribute('aria-pressed', String(!translated));
  $('#translated').setAttribute('aria-pressed', String(translated));
  updateControls();
}

function progress(message, percent) {
  mic.disabled = true;
  $('#reading').hidden = false;
  text.hidden = $('.reader-tools').hidden = true;
  $('#original').disabled = $('#translated').disabled = true;
  $('#reading strong').textContent = message;
  if (percent === undefined) $('#reading progress').removeAttribute('value');
  else $('#reading progress').value = percent;
  note.textContent = '';
}

function readAloud() {
  cancelMic();
  if (readingAloud) return silence();
  readingAloud = true;
  $('#read-aloud span').textContent = 'Стоп';
  speak(text.value, text.lang, success => {
    readingAloud = false;
    $('#read-aloud span').textContent = 'Озвучить';
    if (success === false) note.textContent = 'Голос недоступен. Проверь язык устройства или нажми «Озвучить».';
  });
}

async function showTranslation(autoplay) {
  cancelMic();
  silence();
  const { signal } = controller;
  if (!translation) {
    progress('Загружаю переводчик…');
    try {
      const target = await translate(original, from, signal, percent => progress('Перевожу…', percent));
      if (signal.aborted) return;
      if (!target) throw new Error('Empty translation');
      translation = target;
    } catch {
      if (!signal.aborted) show(false, 'Не удалось перевести. Проверь интернет и снова нажми «Перевод».');
      return;
    }
  }
  show(true);
  if (autoplay && !document.hidden) readAloud();
}

export async function openDocument(canvas, translateFirst, autoplay) {
  silence();
  controller = new AbortController();
  const { signal } = controller;
  original = translation = '';
  from = 'en';
  show(false);
  progress('Ищу текст…', 0);
  reader.showModal();
  try {
    const result = await recognizeText(canvas, {
      signal, onProgress: value => progress(value < 45 ? 'Загружаю модели…' : 'Читаю текст…', value),
    });
    if (signal.aborted) return;
    if (!result) return show(false, 'Не вижу текста. Сними ближе или введи текст вручную.');
    original = result;
    from = languageOf(original);
    if (translateFirst) return showTranslation(autoplay);
    show(false, 'Текст можно исправить перед переводом.');
    if (autoplay && !document.hidden) readAloud();
  } catch {
    if (!signal.aborted) show(false, 'Не удалось прочитать фото. Проверь интернет или введи текст вручную.');
  }
}

function close() {
  controller?.abort();
  cancelMic();
  silence();
  text.value = original = translation = '';
  reader.close();
}

export function closeDocument() {
  if (reader.open) close();
}

function cancelMic() {
  if (mic.getAttribute('aria-pressed') !== 'true') return;
  stopListening();
  mic.setAttribute('aria-pressed', 'false');
  note.textContent = '';
}

mic.onclick = () => {
  if (mic.getAttribute('aria-pressed') === 'true') return cancelMic();
  mic.setAttribute('aria-pressed', 'true');
  note.textContent = 'Слушаю… Скажи «Прочитай», «Переведи» или «Стоп».';
  listen(phrase => {
    cancelMic();
    if (!text.value.trim()) return;
    const { action } = parseCommand(phrase);
    if (action === 'read' || action === 'repeat') readAloud();
    else if (action === 'translate') showTranslation(true);
    else if (action !== 'stop') note.textContent = 'Скажи «Прочитай» или «Переведи».';
  }, message => {
    cancelMic();
    note.textContent = message;
  });
};
document.addEventListener('visibilitychange', () => { if (document.hidden) cancelMic(); });
reader.oncancel = event => { event.preventDefault(); close(); };
$('.dismiss').onclick = close;
voice.onclick = readAloud;
$('#original').onclick = () => { cancelMic(); silence(); show(false); };
$('#translated').onclick = () => showTranslation(false);
$('#direction').onclick = () => {
  cancelMic();
  silence();
  from = from === 'en' ? 'ru' : 'en';
  translation = '';
  show(false, 'Язык оригинала изменён. Нажми «Перевод».');
};
text.oninput = () => {
  cancelMic();
  silence();
  original = text.value;
  translation = '';
  text.lang = from = languageOf(original);
  note.textContent = '';
  updateControls();
};
$('#copy-text').onclick = async () => {
  try {
    await navigator.clipboard.writeText(text.value);
    note.textContent = 'Текст скопирован';
  } catch {
    text.select();
    note.textContent = 'Выбери «Скопировать» в меню устройства.';
  }
};
