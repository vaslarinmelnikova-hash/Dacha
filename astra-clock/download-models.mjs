// Run once per fresh checkout. The host serves these separately from the build.
import { mkdir, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';

const base = 'https://storage.googleapis.com/bergamot-models-sandbox/0.3.3';
const path = 'public/__cursor/assets/translation';
const registry = await (await fetch(`${base}/registry.json`)).json();
await mkdir(path, { recursive: true });
for (const pair of ['enru', 'ruen']) {
  for (const part of ['model', 'lex', 'vocab']) {
    const { name, expectedSha256Hash } = registry[pair][part];
    const response = await fetch(`${base}/${pair}/${name}`);
    if (!response.ok) throw Error(`${name}: HTTP ${response.status}`);
    const data = new Uint8Array(await response.arrayBuffer());
    if (createHash('sha256').update(data).digest('hex') !== expectedSha256Hash) {
      throw Error(`Invalid checksum for ${name}`);
    }
    await writeFile(`${path}/${pair}-${part}.bin`, data);
    console.log(name, data.length);
  }
}
