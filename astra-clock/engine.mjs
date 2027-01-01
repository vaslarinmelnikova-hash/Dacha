// A blob worker inherits the page's same-origin connection policy.
import VisionWorker from './vision.worker.mjs?worker&inline';

// A single in-flight image bounds memory use and avoids building up a queue
// of stale frames when inference is slower than the camera.
export function createEngine() {
  let worker, pending, local, closed = false;
  function disposeWorker() {
    worker?.terminate();
    worker = null;
    pending?.reject(new Error('Worker stopped'));
    pending = null;
  }

  async function startWorker() {
    if (typeof OffscreenCanvas !== 'undefined' && typeof createImageBitmap === 'function') {
      try {
        worker = new VisionWorker();
        worker.onmessage = ({ data }) => {
          if (data.error) pending?.reject(new Error(data.error));
          else pending?.resolve(data);
          pending = null;
        };
        worker.onerror = disposeWorker;
        await new Promise((resolve, reject) => { pending = { resolve, reject }; });
        return true;
      } catch {
        disposeWorker();
      }
    }
    return false;
  }

  async function startLocal() {
    if (closed) return;
    const { createDetectors } = await import('./detectors.mjs');
    local = await createDetectors();
    if (closed) local.close();
  }

  async function runWorker(canvas, timestamp, layers) {
    const frame = await createImageBitmap(canvas);
    if (closed) {
      frame.close();
      return;
    }
    return new Promise((resolve, reject) => {
      pending = { resolve, reject };
      worker.postMessage({ frame, timestamp, layers }, [frame]);
    });
  }

  return {
    async start() {
      if (!await startWorker()) await startLocal();
    },
    async detect(canvas, layers) {
      const timestamp = performance.now();
      if (worker) {
        try {
          return await runWorker(canvas, timestamp, layers);
        } catch {
          disposeWorker();
        }
      }
      if (!local) await startLocal();
      if (!closed) return local.detect(canvas, timestamp, layers);
    },
    close() {
      closed = true;
      disposeWorker();
      local?.close();
    },
  };
}
