export function languageOf(text) {
  const letters = re => text.match(re)?.length ?? 0;
  return letters(/[а-яё]/gi) > letters(/[a-z]/gi) ? 'ru' : 'en';
}

// One worker per document, with the model and its text dropped on close.
// Talk directly to the package's worker to transfer rather than clone weights.
export async function translate(text, from, signal, progress) {
  const pair = { from, to: from === 'en' ? 'ru' : 'en' };
  const worker = new Worker('/bergamot/translator-worker.js');
  const controller = new AbortController();
  const abort = () => controller.abort();
  const timeout = setTimeout(abort, 120000);
  signal.addEventListener('abort', abort);
  let id = 0;
  function call(name, args, transfer = []) {
    return new Promise((resolve, reject) => {
      const cancel = () => reject(new Error('Translation interrupted'));
      controller.signal.throwIfAborted();
      controller.signal.addEventListener('abort', cancel, { once: true });
      worker.onerror = cancel;
      worker.onmessage = ({ data }) => {
        if (data.id !== id) return;
        controller.signal.removeEventListener('abort', cancel);
        if (data.error) reject(new Error(data.error.message));
        else resolve(data.result);
      };
      worker.postMessage({ id: ++id, name, args }, transfer);
    });
  }
  async function load(part) {
    const url = `/__cursor/assets/translation/${pair.from}${pair.to}-${part}.bin`;
    const response = await fetch(url, { signal: controller.signal });
    if (!response.ok || response.headers.get('content-type')?.includes('text/html')) {
      throw new Error('Missing translation model');
    }
    return response.arrayBuffer();
  }
  try {
    signal.throwIfAborted();
    const [model, shortlist, vocab] = await Promise.all([
      load('model'), load('lex'), load('vocab'), call('initialize', [{}]),
    ]);
    await call('loadTranslationModel', [pair, { model, shortlist, vocabs: [vocab] }], [model, shortlist, vocab]);
    const parts = text.match(/[\s\S]{1,800}(?:\s|$)|[\s\S]{1,800}/g) || [];
    let output = '';
    for (const [index, part] of parts.entries()) {
      progress(Math.floor(100 * index / parts.length));
      const [{ target }] = await call('translate', [{
        models: [pair], texts: [{ text: part.trim(), html: false, qualityScores: false }],
      }]);
      output += target.text + (part.endsWith('\n') ? '\n' : ' ');
    }
    return output.trim();
  } finally {
    clearTimeout(timeout);
    signal.removeEventListener('abort', abort);
    abort();
    worker.terminate();
  }
}
