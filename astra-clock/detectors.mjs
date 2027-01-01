import { HandLandmarker, ObjectDetector } from '@mediapipe/tasks-vision';
import loader from '@mediapipe/tasks-vision/vision_wasm_module_internal.js?url&no-inline';
import binary from '@mediapipe/tasks-vision/vision_wasm_module_internal.wasm?url';
import objects from './efficientdet_lite0.tflite?url';
import hands from './hand_landmarker.task?url';

// Use absolute, same-origin URLs even when running from a bundled worker.
const asset = path => new URL(path, location.href).href;
const files = { wasmLoaderPath: '', wasmBinaryPath: asset(binary) };

export async function createDetectors() {
  // MediaPipe clears ModuleFactory after each initialization, but browsers
  // execute an ES module only once. Reuse its export for the second task.
  const { default: factory } = await import(/* @vite-ignore */ asset(loader));
  globalThis.ModuleFactory = factory;
  const detector = await ObjectDetector.createFromOptions(files, {
    baseOptions: { modelAssetPath: asset(objects) },
    runningMode: 'VIDEO',
    scoreThreshold: .42,
    maxResults: 6,
  });
  let tracker;
  try {
    globalThis.ModuleFactory = factory;
    tracker = await HandLandmarker.createFromOptions(files, {
      baseOptions: { modelAssetPath: asset(hands) },
      runningMode: 'VIDEO',
      numHands: 2,
    });
  } catch (error) {
    detector.close();
    throw error;
  }
  return {
    detect(frame, timestamp, layers) {
      const boxes = layers.objects ? detector.detectForVideo(frame, timestamp).detections.map(
        ({ boundingBox: box, categories: [category] }) => ({
          name: category.categoryName,
          score: category.score,
          x: box.originX / frame.width,
          y: box.originY / frame.height,
          w: box.width / frame.width,
          h: box.height / frame.height,
        })
      ) : [];
      const palms = layers.hands ? tracker.detectForVideo(frame, timestamp).landmarks : [];
      return { boxes, palms };
    },
    close() {
      tracker.close();
      detector.close();
    },
  };
}
