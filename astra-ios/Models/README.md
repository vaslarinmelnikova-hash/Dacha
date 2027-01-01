# ASTRA on-device models

Both packages are **compiled by Xcode** into `.mlmodelc` resources. No Python
environment, network connection or external runtime is needed by the app.

- [LW-DETR Tiny Objects365](https://huggingface.co/stevenbucaille/lwdetr_tiny_30e_objects365/tree/0d04f8a44cc195a90db2a2f1596b613a32b05688)
  (Apache-2.0): general detector, including categories familiar from COCO.
  This checkpoint emits **one-based** Objects365 IDs, not the zero-based
  indices of the `config.json` labels. `ObjectDetector.swift` names a subset
  in Russian and ignores unknown classes. Boxes are normalized `(cx,cy,w,h)`.
- [EfficientViT-Seg B1 ADE20K](https://huggingface.co/han-cai/efficientvit-seg/tree/cf3ccaf9cbaf670a2cb283612773546824ca0aa1)
  (Apache-2.0), [MIT Han Lab implementation](https://github.com/mit-han-lab/efficientvit/tree/de7d7733cc0329f391b33f1f459271562ec27bd5):
  room analysis only. Each 64×64 cell has a zero-based category and a
  probability. ASTRA bounds connected interior regions such as windows,
  wardrobes and doors. These are estimates, not reliable navigation cues.

Distribute the [Apache license text](../../astra-clock/public/room-LICENSE.txt)
with both models. ASTRA changes: fixed 512×512 RGB input with ImageNet
normalization, sigmoid or softmax and best-class selection, static anchors
and positions, rank-reduced attention and equivalent separable bicubic resize.
Converted to iOS 18 ML Programs with FP16 weights; keep sensitive segmentation
attention calculations in FP32. `labels` are Int32; `scores` and `boxes` are Float32.

## Rebuild (optional)

From `astra-ios/`, use Linux x86-64 with Python 3.12 and a fresh virtual
environment. The dependencies below are only for the offline exporter,
including imports pulled in by EfficientViT's training modules.

```sh
python -m pip install --index-url https://download.pytorch.org/whl/cpu \
  torch==2.16.0 torchvision==0.29.2
python -m pip install coremltools==9.0 transformers==5.27.1 numpy==2.3.5 \
  pillow==13.0.0 timm==1.0.32 triton==3.9.0 omegaconf==2.4.0 \
  segment-anything==1.0 onnx onnxsim onnxruntime

work=$(mktemp -d)
lw=https://huggingface.co/stevenbucaille/lwdetr_tiny_30e_objects365/resolve/0d04f8a44cc195a90db2a2f1596b613a32b05688
curl -fL "$lw/config.json" -o "$work/config.json"
curl -fL "$lw/model.safetensors" -o "$work/model.safetensors"
curl -fL https://huggingface.co/han-cai/efficientvit-seg/resolve/cf3ccaf9cbaf670a2cb283612773546824ca0aa1/efficientvit_seg_b1_ade20k.pt -o "$work/ade.pt"
mkdir "$work/efficientvit"
curl -fL https://github.com/mit-han-lab/efficientvit/archive/de7d7733cc0329f391b33f1f459271562ec27bd5.tar.gz | tar xz -C "$work/efficientvit" --strip-components=1
export PYTHONPATH="$work/efficientvit"
python Tools/export_models.py "$work" objects ../astra-clock/*.jpg
python Tools/export_models.py "$work" room ../astra-clock/*.jpg
```

The exporter compares the specialized TorchScript outputs against the original
PyTorch models on the supplied photos **before** conversion. PyTorch 2.16 is
newer than coremltools 9's tested versions and uses internal TorchScript
imports. Conversion is possible on Linux; Apple's Core ML runtime is not.
Package UUIDs and conversion dates vary. Input SHA-256 values:

```text
8df95eac05fcbbbc4f7bd066564e82fd669129b0054282c1d9711e09849593a1  config.json
13819d11f5cd0531f7f00bd93cca451838a808d09b42d51dc54667d9f82cd13a  model.safetensors
59cca6a7ff4d1a6494b7f12072c6a68fee40ef401e971f26af01a2e0f3c8f5e7  ade.pt
```

## Run the compiled-model smoke test

From `astra-ios/` on macOS 15+ with Xcode 16+, run:

```sh
out=$(mktemp -d)
xcrun coremlcompiler compile Models/LWDetrTiny.mlpackage "$out"
xcrun coremlcompiler compile Models/EfficientViT.mlpackage "$out"
xcrun swiftc -swift-version 5 ASTRA/Core/Assistant.swift ASTRA/ObjectDetector.swift \
  Tools/CheckModels.swift -o "$out/check-models"
"$out/check-models"
```

This exercises Apple's image preprocessing, both compiled models, Russian
labels, room-only detections and box bounds on the desk and living-room photos.
