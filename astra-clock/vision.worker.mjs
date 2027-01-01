import { createDetectors } from './detectors.mjs';

async function start() {
  // WebKit can expose OffscreenCanvas yet limit WebGL to the main thread.
  // MediaPipe won't report this until the first frame without a preflight.
  const gl = new OffscreenCanvas(1, 1).getContext('webgl2');
  if (!gl) throw new Error('Worker WebGL unavailable');
  gl.getExtension('WEBGL_lose_context')?.loseContext();
  const detectors = await createDetectors();
  self.onmessage = async ({ data: { frame, timestamp, layers } }) => {
    try {
      self.postMessage(await detectors.detect(frame, timestamp, layers));
    } catch (error) {
      self.postMessage({ error: error.message });
    } finally {
      frame.close();
    }
  };
  self.postMessage({ ready: true });
}

start().catch(error => self.postMessage({ error: error.message }));
