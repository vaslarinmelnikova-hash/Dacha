import { readFileSync } from 'node:fs';
import { defineConfig } from 'vite';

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
  }],
});
