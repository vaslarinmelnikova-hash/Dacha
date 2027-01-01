const Recognition = window.SpeechRecognition || window.webkitSpeechRecognition;
export const canListen = !!Recognition;
let recognition, speech;

export function stopListening() {
  const current = recognition;
  recognition = null;
  current?.abort();
}

export function listen(onCommand, onFailure) {
  stopListening();
  silence();
  const fail = message => {
    recognition = null;
    onFailure(message);
  };
  try {
    const mic = new Recognition();
    recognition = mic;
    mic.lang = 'ru-RU';
    mic.continuous = false;
    mic.interimResults = false;
    mic.onresult = event => {
      if (mic !== recognition) return;
      const text = event.results[0][0].transcript.trim();
      stopListening();
      onCommand(text);
    };
    mic.onerror = event => {
      if (mic !== recognition) return;
      const errors = {
        'not-allowed': 'Нет доступа к микрофону',
        'service-not-allowed': 'Браузер запретил распознавание речи',
        'audio-capture': 'Микрофон недоступен',
        network: 'Сервис распознавания речи недоступен',
      };
      fail(errors[event.error] || 'Не расслышала. Повтори команду');
    };
    mic.onend = () => {
      if (mic === recognition) fail('Не расслышала. Попробуй ещё раз');
    };
    mic.start();
  } catch {
    fail('Голосовой ввод недоступен');
  }
}

export function silence() {
  if (!speech) return;
  const { finish } = speech;
  speech = null;
  window.speechSynthesis?.cancel();
  finish();
}

export function speak(text, lang, finish) {
  silence();
  const engine = window.speechSynthesis;
  if (!engine || !window.SpeechSynthesisUtterance) return finish(false);
  // Long utterances can be silently truncated by mobile speech engines.
  const parts = text.trim().match(/[\s\S]{1,170}(?:\s|$)|[\s\S]{1,170}/g) || [];
  const job = { finish };
  speech = job;
  function next(success) {
    if (job !== speech) return;
    if (!success || !parts.length) {
      speech = null;
      finish(success);
      return;
    }
    const phrase = new SpeechSynthesisUtterance(parts.shift());
    phrase.lang = lang === 'ru' ? 'ru-RU' : 'en-US';
    const offline = engine.getVoices().find(voice => voice.localService && voice.lang.startsWith(lang));
    if (offline) phrase.voice = offline;
    phrase.onend = () => next(true);
    phrase.onerror = () => next(false);
    engine.speak(phrase);
  }
  next(true);
}
