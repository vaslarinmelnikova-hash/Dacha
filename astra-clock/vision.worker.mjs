import { createDetectors } from './detectors.mjs';

async function start() {
  const detectors = await createDetectors();
  self.onmessage = ({ data: { frame, timestamp, layers } }) => {
    try {
      self.postMessage(detectors.detect(frame, timestamp, layers));
    } catch (error) {
      self.postMessage({ error: error.message });
    } finally {
      frame.close();
    }
  };
  self.postMessage({ ready: true });
}

start().catch(error => self.postMessage({ error: error.message }));
