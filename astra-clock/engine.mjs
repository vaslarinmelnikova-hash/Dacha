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

  async function start() {
    if (typeof OffscreenCanvas !== 'undefined' && typeof createImageBitmap === 'function') {
      try {
        worker = new Worker(new URL('./vision.worker.mjs', import.meta.url), { type: 'module' });
        worker.onmessage = ({ data }) => {
          if (data.error) pending?.reject(new Error(data.error));
          else pending?.resolve(data);
          pending = null;
        };
        worker.onerror = disposeWorker;
        await new Promise((resolve, reject) => { pending = { resolve, reject }; });
        return;
      } catch {
        disposeWorker();
      }
    }
    // Older Safari releases may lack WebGL in workers.
    if (closed) return;
    const { createDetectors } = await import('./detectors.mjs');
    local = await createDetectors();
    if (closed) local.close();
  }

  return {
    start,
    async detect(canvas, layers) {
      const timestamp = performance.now();
      if (local) return local.detect(canvas, timestamp, layers);
      const frame = await createImageBitmap(canvas);
      if (closed) {
        frame.close();
        return;
      }
      return new Promise((resolve, reject) => {
        pending = { resolve, reject };
        worker.postMessage({ frame, timestamp, layers }, [frame]);
      });
    },
    close() {
      closed = true;
      disposeWorker();
      local?.close();
    },
  };
}
