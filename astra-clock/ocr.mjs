const langs = 'rus+eng';
const lstmOnly = 1;
const sparseText = '11'; // Read separate signs and labels as well as text blocks.

// Textures on walls and clothing often produce dozens of isolated glyphs in
// sparse mode. Score whole lines so uncertain words in a sentence survive.
export function readableLines(tsv) {
  const lines = new Map();
  for (const row of tsv.split('\n')) {
    const fields = row.split('\t');
    if (fields[0] !== '5' || !fields[11]?.trim()) continue;
    const id = fields.slice(1, 5).join(':');
    if (!lines.has(id)) lines.set(id, []);
    lines.get(id).push({ word: fields[11].trim(), confidence: Number(fields[10]) });
  }
  const result = [];
  for (const words of lines.values()) {
    const text = words.map(item => item.word).join(' ');
    const length = text.match(/[\p{L}\p{N}]/gu)?.length ?? 0;
    const mean = words.reduce((sum, item) => sum + item.confidence, 0) / words.length;
    if (length && mean >= (length < 3 ? 87 : length < 6 ? 60 : 35)) result.push(text);
  }
  return result.join('\n');
}

// Tesseract.js 7's createWorker() only exposes the worker after initialization.
// Drive its browser worker directly so cancellation also stops model downloads.
export async function recognizeText(canvas, { signal, onProgress } = {}) {
  signal?.throwIfAborted();
  onProgress?.(0);
  const blob = await new Promise(resolve => canvas.toBlob(resolve));
  if (!blob) throw new Error('Could not encode the image for OCR');
  const image = new Uint8Array(await blob.arrayBuffer());
  signal?.throwIfAborted();

  const base = new URL(`${import.meta.env.BASE_URL}ocr/`, location.href);
  const worker = new Worker(new URL('worker.min.js', base));
  let percent = 0;
  let rejectJob;
  const abort = () => rejectJob(signal.reason);
  signal?.addEventListener('abort', abort, { once: true });
  worker.onerror = event => rejectJob(new Error(event.message || 'OCR worker failed'));
  worker.onmessageerror = () => rejectJob(new Error('Invalid OCR worker response'));

  const run = (action, payload, start, end) => new Promise((resolve, reject) => {
    rejectJob = reject;
    worker.onmessage = ({ data: { status, data } }) => {
      if (status === 'reject') reject(new Error(data));
      if (status === 'resolve') resolve(data);
      if (status === 'progress') {
        const next = Math.min(end, Math.round(start + data.progress * (end - start)));
        if (next > percent) {
          percent = next;
          try { onProgress?.(percent); } catch (error) { reject(error); }
        }
      }
    };
    worker.postMessage({ action, payload }, action === 'recognize' ? [image.buffer] : []);
  });

  // A failed WASM initialization may leave Tesseract's load promise pending.
  const timeout = setTimeout(() => rejectJob(new Error('OCR initialization timed out')), 90_000);
  try {
    const corePath = `${base}tesseract-core-simd-lstm.js`;
    await run('load', { options: { lstmOnly: true, corePath } }, 0, 10);
    await run('loadLanguage', {
      langs, options: { langPath: base.href, cacheMethod: 'none' },
    }, 10, 35);
    await run('initialize', { langs, oem: lstmOnly }, 35, 45);
    clearTimeout(timeout);
    const result = await run('recognize', {
      image, options: { tessedit_pageseg_mode: sparseText }, output: { tsv: true },
    }, 45, 99);
    onProgress?.(100);
    return readableLines(result.tsv);
  } finally {
    clearTimeout(timeout);
    signal?.removeEventListener('abort', abort);
    worker.terminate();
  }
}
