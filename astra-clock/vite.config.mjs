import { createReadStream, readFileSync } from 'node:fs';
import { defineConfig } from 'vite';

// Preserve the filenames Tesseract expects. Ship only one LSTM core, with
// a separate, streamable WASM binary, and the two quantized language models.
const ocrFiles = new Map([
  ['worker.min.js', 'tesseract.js/dist/worker.min.js'],
  ['worker.min.js.LICENSE.txt', 'tesseract.js/dist/worker.min.js.LICENSE.txt'],
  ['tesseract-core-simd-lstm.js', 'tesseract.js-core/tesseract-core-simd-lstm.js'],
  ['tesseract-core-simd-lstm.wasm', 'tesseract.js-core/tesseract-core-simd-lstm.wasm'],
  ...['rus', 'eng'].map(lang => [
    `${lang}.traineddata.gz`, `@tesseract.js-data/${lang}/4.0.0_best_int/${lang}.traineddata.gz`,
  ]),
]);
const dependency = path => new URL(`./node_modules/${path}`, import.meta.url);

export default defineConfig({
  plugins: [{
    name: 'mediapipe-notices',
    generateBundle() {
      for (const file of ['LICENSE', 'NOTICE']) {
        this.emitFile({
          type: 'asset',
          fileName: `mediapipe-${file}.txt`,
          source: readFileSync(new URL(`./node_modules/@mediapipe/tasks-vision/${file}`, import.meta.url)),
        });
      }
    },
  }, {
    name: 'local-ocr',
    configureServer(server) {
      server.middlewares.use(`${server.config.base}ocr`, (req, res, next) => {
        const file = ocrFiles.get(req.url.slice(1).split('?')[0]);
        if (!file) return next();
        if (file.endsWith('.js')) res.setHeader('Content-Type', 'text/javascript');
        if (file.endsWith('.wasm')) res.setHeader('Content-Type', 'application/wasm');
        createReadStream(dependency(file)).on('error', next).pipe(res);
      });
    },
    generateBundle() {
      for (const [name, file] of ocrFiles) {
        this.emitFile({ type: 'asset', fileName: `ocr/${name}`, source: readFileSync(dependency(file)) });
      }
      const license = file => readFileSync(dependency(file), 'utf8');
      this.emitFile({
        type: 'asset',
        fileName: 'ocr-LICENSE.txt',
        source: [
          'Tesseract.js, Tesseract.js-core and Tesseract language models (Apache-2.0)',
          'https://github.com/naptha/tesseract.js — https://github.com/naptha/tesseract.js-core',
          'https://github.com/naptha/tessdata/tree/gh-pages/4.0.0_best_int',
          license('tesseract.js/LICENSE.md'),
          'Worker dependencies:', license('tesseract.js/dist/worker.min.js.LICENSE.txt'),
          'wasm-feature-detect: Copyright 2017 Google Inc. (Apache-2.0)', license('idb-keyval/LICENCE'),
          '@tesseract.js-data/rus and @tesseract.js-data/eng packages by Balearica and jeromewu (MIT)',
          'is-url (MIT)', license('is-url/LICENSE-MIT'),
          license('regenerator-runtime/LICENSE'), license('zlibjs/LICENSE'), license('bmp-js/LICENSE'),
        ].join('\n\n'),
      });
    },
  }],
});
