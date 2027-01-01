"""Convert the pinned ASTRA checkpoints (see Models/README.md)."""

import argparse
from pathlib import Path
from types import MethodType

import coremltools as ct
import numpy as np
from PIL import Image
import torch
from torch.jit._freeze import freeze
from torch.jit._trace import trace


class Predictor(torch.nn.Module):
    def __init__(self, directory, segmentation):
        super().__init__()
        self.segmentation = segmentation
        if segmentation:
            from efficientvit.models.efficientvit.seg import efficientvit_seg_b1

            self.net = efficientvit_seg_b1(dataset="ade20k")
            weights = torch.load(directory / "ade.pt", map_location="cpu", weights_only=True)
            self.net.load_state_dict(weights.get("state_dict", weights))
        else:
            from transformers import LwDetrForObjectDetection

            self.net = LwDetrForObjectDetection.from_pretrained(
                directory, local_files_only=True, use_kernels=False, attn_implementation="eager"
            )
        self.register_buffer("mean", torch.tensor([.485, .456, .406]).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor([.229, .224, .225]).view(1, 3, 1, 1))

    def forward(self, pixels):
        result = self.net((pixels / 255 - self.mean) / self.std)
        if self.segmentation:
            scores, labels = result.softmax(dim=1).max(dim=1)
            return scores, labels.int()
        scores, labels = result.logits.sigmoid().max(dim=2)
        return scores, labels.int(), result.pred_boxes


def single_level_attention(self, hidden_states, encoder_hidden_states, position_embeddings,
                           reference_points, **kwargs):
    # Same deformable attention, dropping the singleton feature-level axis
    # before forming the sampling grid. Core ML only supports rank <= 5.
    queries = hidden_states + position_embeddings
    values = self.value_proj(encoder_hidden_states).transpose(1, 2).reshape(16, 16, 32, 32)
    offsets = self.sampling_offsets(queries).reshape(1, 100, 16, 2, 2)
    centers, sizes = reference_points.reshape(1, 100, 1, 1, 4).chunk(2, -1)
    locations = centers + offsets / 2 * sizes * 0.5
    grid = (2 * locations - 1).transpose(1, 2).reshape(16, 100, 2, 2)
    samples = torch.nn.functional.grid_sample(values, grid, align_corners=False)
    weights = self.attention_weights(queries).reshape(1, 100, 16, 2).softmax(-1)
    weighted = samples * weights.transpose(1, 2).reshape(16, 1, 100, 2)
    output = weighted.sum(-1).reshape(1, 256, 100).transpose(1, 2).contiguous()
    return self.output_proj(output), weights


def specialize(model):
    if model.segmentation:
        from efficientvit.models.nn import UpSampleLayer

        # Bicubic resize is separable. Apply it to a basis once and use the
        # resulting interpolation matrix in both directions at inference.
        for layer in model.modules():
            if isinstance(layer, UpSampleLayer):
                size = 64 // layer.factor
                basis = torch.eye(size).reshape(1, size, 1, size)
                matrix = layer(basis)[0, :, 0, :].contiguous()
                layer.forward = lambda x, m=matrix: m.T @ (x @ m)
        return

    from transformers.models.lw_detr.modeling_lw_detr import (
        LwDetrMultiscaleDeformableAttention, LwDetrViTEmbeddings,
    )

    # Every input is stretched to 512x512, with no masked or padded cells.
    detector = model.net.model
    _, anchors, invalid = detector.gen_encoder_output_proposals(
        torch.zeros(1, 1024, 256), torch.zeros(1, 1024, dtype=torch.bool), [(32, 32)]
    )
    assert not invalid.any()
    detector.gen_encoder_output_proposals = lambda x, *_: (x, anchors, invalid)
    for module in model.modules():
        if isinstance(module, LwDetrViTEmbeddings):
            # The bicubic interpolation depends only on the fixed image size.
            positions = module.get_absolute_positions(module.position_embeddings, True, 32, 32)
            module.get_absolute_positions = lambda *_: positions
        if isinstance(module, LwDetrMultiscaleDeformableAttention):
            module.forward = MethodType(single_level_attention, module)


def convert(directory, segmentation, photos):
    name = "EfficientViT" if segmentation else "LWDetrTiny"
    model = Predictor(directory, segmentation).eval()
    x = torch.zeros((1, 3, 512, 512))
    inputs = {}
    for photo in photos:
        image = Image.open(photo).convert("RGB").resize((512, 512), Image.Resampling.BILINEAR)
        pixels = torch.tensor(np.asarray(image), dtype=torch.float32).permute(2, 0, 1)[None]
        inputs[photo] = (pixels, model(pixels))
    specialize(model)
    traced = freeze(trace(model, x, check_trace=False), optimize_numerics=False)
    for photo, (pixels, reference) in inputs.items():
        prediction = traced(pixels)
        torch.testing.assert_close(prediction, reference)
        scores, labels = prediction[:2]
        if segmentation:
            print(photo, torch.bincount(labels.flatten().long()).topk(10))
        else:
            print(photo, [(int(labels[0, i]), round(float(scores[0, i]), 3))
                          for i in scores[0].argsort(descending=True) if scores[0, i] >= .25])

    outputs = [ct.TensorType(name="scores", dtype=np.float32), ct.TensorType(name="labels", dtype=np.int32)]
    if not segmentation:
        outputs.append(ct.TensorType(name="boxes", dtype=np.float32))
    converted = ct.convert(
        traced,
        inputs=[ct.ImageType(name="pixels", shape=x.shape, color_layout=ct.colorlayout.RGB)],
        outputs=outputs,
        minimum_deployment_target=ct.target.iOS18,
        skip_model_load=True,
        compute_precision=ct.transform.FP16ComputePrecision(
            op_selector=lambda op: not segmentation or op.op_type not in {"matmul", "real_div", "add"}
        ),
    )
    converted.license = "Apache-2.0"
    converted.short_description = (
        "EfficientViT-Seg B1, ADE20K (zero-based)" if segmentation
        else "LW-DETR Tiny, Objects365 (one-based); normalized center x, center y, width, height"
    )
    destination = Path(__file__).resolve().parents[1] / "Models" / f"{name}.mlpackage"
    destination.parent.mkdir(exist_ok=True)
    converted.save(str(destination))
    print(converted.get_spec().description)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("model", choices=["objects", "room"])
    parser.add_argument("photos", type=Path, nargs="*")
    args = parser.parse_args()
    torch.set_num_threads(3)
    torch.set_grad_enabled(False)
    convert(args.directory, args.model == "room", args.photos)
