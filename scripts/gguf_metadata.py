#!/usr/bin/env python3
"""Dump selected GGUF metadata/tensor-type summary as JSON (stdlib only).

Used by the LoyalAI/loyal-6gb audit to record the ternary/prism metadata and
tensor type counts of the single 6.16 GB GGUF without loading the model.
"""
import argparse
import hashlib
import json
import struct
import sys

GGML_TYPES = {
    0: "F32", 1: "F16", 2: "Q4_0", 3: "Q4_1", 6: "Q5_0", 7: "Q5_1",
    8: "Q8_0", 9: "Q8_1", 10: "Q2_K", 11: "Q3_K", 12: "Q4_K", 13: "Q5_K",
    14: "Q6_K", 15: "Q8_K", 16: "IQ2_XXS", 17: "IQ2_XS", 18: "IQ3_XXS",
    19: "IQ1_S", 20: "IQ4_NL", 21: "IQ3_S", 22: "IQ2_S", 23: "IQ4_XS",
    24: "I8", 25: "I16", 26: "I32", 27: "I64", 28: "F64", 29: "IQ1_M",
    30: "BF16", 34: "TQ1_0", 35: "TQ2_0", 39: "MXFP4",
}
SCALAR_FORMATS = {0: "<B", 1: "<b", 2: "<H", 3: "<h", 4: "<I", 5: "<i",
                  6: "<f", 7: "<?", 10: "<Q", 11: "<q", 12: "<d"}


class Reader:
    def __init__(self, fh):
        self.fh = fh

    def read(self, n):
        data = self.fh.read(n)
        if len(data) != n:
            raise EOFError(f"short read {len(data)} != {n}")
        return data

    def scalar(self, fmt):
        return struct.unpack(fmt, self.read(struct.calcsize(fmt)))[0]

    def string(self):
        return self.read(self.scalar("<Q")).decode("utf-8", "replace")


def read_value(r, vtype, skip_huge=True):
    if vtype in SCALAR_FORMATS:
        return r.scalar(SCALAR_FORMATS[vtype])
    if vtype == 8:
        return r.string()
    if vtype == 9:
        elem_type = r.scalar("<I")
        count = r.scalar("<Q")
        if elem_type == 8:
            if skip_huge and count > 256:
                for _ in range(count):
                    r.string()
                return {"_array": "string", "count": count}
            return [r.string() for _ in range(count)]
        if elem_type in SCALAR_FORMATS:
            fmt = SCALAR_FORMATS[elem_type]
            size = struct.calcsize(fmt)
            if skip_huge and count * size > 1_000_000:
                r.read(count * size)
                return {"_array": GGML_TYPES.get(elem_type, str(elem_type)), "count": count}
            vals = [r.scalar(fmt) for _ in range(count)]
            if len(vals) > 64:
                return {"_array_first_16": vals[:16], "count": count}
            return vals
        raise ValueError(f"unsupported array elem type {elem_type}")
    raise ValueError(f"unsupported value type {vtype}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("model")
    ap.add_argument("--out", default="")
    args = ap.parse_args()
    meta = {}
    tensor_types = {}
    tensor_count = 0
    with open(args.model, "rb") as fh:
        magic = fh.read(4)
        if magic != b"GGUF":
            raise SystemExit(f"bad magic: {magic!r}")
        version = struct.unpack("<I", fh.read(4))[0]
        n_tensors = struct.unpack("<Q", fh.read(8))[0]
        n_kv = struct.unpack("<Q", fh.read(8))[0]
        r = Reader(fh)
        for _ in range(n_kv):
            key = r.string()
            vtype = struct.unpack("<I", fh.read(4))[0]
            meta[key] = read_value(r, vtype)
        for _ in range(n_tensors):
            name = r.string()
            n_dims = struct.unpack("<I", fh.read(4))[0]
            dims = [struct.unpack("<Q", fh.read(8))[0] for _ in range(n_dims)]
            gtype = struct.unpack("<I", fh.read(4))[0]
            _offset = struct.unpack("<Q", fh.read(8))[0]
            tname = GGML_TYPES.get(gtype, f"type_{gtype}")
            tensor_types[tname] = tensor_types.get(tname, 0) + 1
            tensor_count += 1
    # Keep the model card-relevant metadata; omit huge tokenizer arrays (already collapsed).
    keep_prefixes = ("general.", "qwen35.", "prism.", "tokenizer.ggml.model",
                     "tokenizer.ggml.pre", "tokenizer.ggml.add_bos_token",
                     "tokenizer.ggml.add_eos_token", "tokenizer.ggml.bos_token_id",
                     "tokenizer.ggml.eos_token_id", "tokenizer.ggml.padding_token_id")
    selected = {k: v for k, v in meta.items() if k.startswith(keep_prefixes)}
    sha = hashlib.sha256()
    with open(args.model, "rb") as fh:
        for chunk in iter(lambda: fh.read(16 * 1024 * 1024), b""):
            sha.update(chunk)
    result = {
        "model": args.model,
        "gguf_version": version,
        "tensor_count": tensor_count,
        "tensor_types": tensor_types,
        "metadata_selected": selected,
        "metadata_key_count": len(meta),
        "file_size_bytes": __import__("os").path.getsize(args.model),
        "sha256": sha.hexdigest(),
    }
    text = json.dumps(result, indent=2, ensure_ascii=False)
    if args.out:
        with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(text + "\n")
        print(f"wrote {args.out}")
    else:
        print(text)


if __name__ == "__main__":
    sys.exit(main())
