import * as ort from 'onnxruntime-web/wasm';
import wasm from 'onnxruntime-web/ort-wasm-simd-threaded.wasm?url';
import segmenter from './efficientvit-b1.onnx?url';
import detector from './lwdetr-tiny.onnx?url';
import { segmentRoom, detectRoom, mergeRoom } from './room.mjs';

ort.env.wasm.wasmPaths = { wasm: new URL(wasm, self.location.origin).href };
ort.env.wasm.numThreads = 1;

function input({ data, width, height }) {
  const plane = width * height;
  const rgb = new Float32Array(3 * plane);
  for (let i = 0; i < plane; i++) {
    rgb[i] = (data[i * 4] / 255 - .485) / .229;
    rgb[plane + i] = (data[i * 4 + 1] / 255 - .456) / .224;
    rgb[2 * plane + i] = (data[i * 4 + 2] / 255 - .406) / .225;
  }
  return { pixels: new ort.Tensor('float32', rgb, [1, 3, height, width]) };
}

// Keep only one model resident. The caller retires this worker after one photo.
async function run(url, analyze) {
  const session = await ort.InferenceSession.create(url, { executionProviders: ['wasm'] });
  try {
    return await analyze(session);
  } finally {
    await session.release();
  }
}

self.onmessage = async ({ data: { room, detail, inset, crop } }) => {
  const boxes = [];
  let failures = 0;
  try {
    boxes.push(...await run(segmenter, async session => segmentRoom(await session.run(input(room)))));
  } catch (error) {
    failures++;
    console.warn('ASTRA EfficientViT:', error);
  }
  self.postMessage({ status: 'Ищу мебель и технику…' });
  try {
    await run(detector, async session => {
      const detections = detectRoom(await session.run(input(detail)));
      boxes.push(...detections);
      // Large close-ups can look different from appliances in a wide shot.
      if (!detections.some(box => box.score >= .5)) {
        boxes.push(...detectRoom(await session.run(input(inset)), crop));
      }
    });
  } catch (error) {
    failures++;
    console.warn('ASTRA LW-DETR:', error);
  }
  self.postMessage({ boxes: mergeRoom(boxes), failures });
};
