import { cpSync } from 'node:fs';

// Bergamot's classic worker loads JS and WASM siblings by their original names.
cpSync('node_modules/@browsermt/bergamot-translator/worker', 'public/bergamot', { recursive: true });
