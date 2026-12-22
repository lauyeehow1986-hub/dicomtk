#!/usr/bin/env python3
"""Record pydicom-decoded reference values for the downloaded conformance files.

The conformance files themselves are NOT bundled: `tools/download_fixtures.R`
caches them in `tools::R_user_dir("dicomtk", "cache")/fixtures/conformance`
(or `$DICOMTK_FIXTURE_DIR/conformance`). This script reads that cache and writes
`tests/testthat/fixtures/conformance_expected.json`, which
`tests/testthat/test-conformance.R` compares dicomtk against.

Requires pydicom >= 3 with pylibjpeg (+ -libjpeg, -openjpeg) and pyjpegls so
that every transfer syntax can be decoded.

Usage:
    python3 tools/make_conformance_expected.py [FIXTURE_DIR]
"""

import json
import os
import sys

import numpy as np
import pydicom
from pydicom.pixels import pixel_array

OUT = os.path.join("tests", "testthat", "fixtures", "conformance_expected.json")


def default_dir():
    env = os.environ.get("DICOMTK_FIXTURE_DIR", "").strip()
    if env:
        return env
    if sys.platform == "darwin":
        base = os.path.expanduser("~/Library/Caches/org.R-project.R/R/dicomtk")
    else:
        base = os.path.join(
            os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")),
            "R", "dicomtk")
    return os.path.join(base, "fixtures")


def stats(arr):
    a = np.asarray(arr, dtype=np.float64)
    return {
        "shape": list(a.shape),
        "sum": float(a.sum()),
        "sumsq": float((a * a).sum()),
        "min": float(a.min()),
        "max": float(a.max()),
    }


def text(v):
    return None if v is None else str(v)


def record(path):
    ds = pydicom.dcmread(path, force=True)
    tsuid = None
    if "TransferSyntaxUID" in getattr(ds, "file_meta", {}):
        tsuid = str(ds.file_meta.TransferSyntaxUID)
    out = {
        "transfer_syntax": tsuid,
        "sop_class_uid": text(ds.get("SOPClassUID")),
        "modality": text(ds.get("Modality")),
        "patient_name": text(ds.get("PatientName")),
        "specific_character_set": (
            list(ds.SpecificCharacterSet)
            if isinstance(ds.get("SpecificCharacterSet"), pydicom.multival.MultiValue)
            else text(ds.get("SpecificCharacterSet"))
        ),
    }
    if "PixelData" in ds and "Rows" in ds:
        out.update(
            rows=int(ds.Rows),
            columns=int(ds.Columns),
            frames=int(ds.get("NumberOfFrames", 1) or 1),
            samples_per_pixel=int(ds.SamplesPerPixel),
            bits_allocated=int(ds.BitsAllocated),
            photometric=str(ds.PhotometricInterpretation),
        )
        try:
            # Frame 1 only, stored values, colour converted to RGB like
            # read_dicom_pixels(frame = 1, rescale = FALSE).
            arr = pixel_array(ds, index=0)
            out["frame1"] = stats(arr)
            if str(ds.PhotometricInterpretation) == "PALETTE COLOR":
                from pydicom.pixels import apply_color_lut
                out["frame1_rgb"] = stats(apply_color_lut(arr, ds))
        except Exception as exc:  # pragma: no cover - reported in JSON
            out["pixel_error"] = f"{type(exc).__name__}: {exc}"
    if "FloatPixelData" in ds or "DoubleFloatPixelData" in ds:
        out["float_pixels"] = True
        out["rows"] = int(ds.Rows)
        out["columns"] = int(ds.Columns)
        out["frames"] = int(ds.get("NumberOfFrames", 1) or 1)
        try:
            out["frame1"] = stats(pixel_array(ds, index=0))
        except Exception as exc:  # pragma: no cover
            out["pixel_error"] = f"{type(exc).__name__}: {exc}"
    if "StructureSetROISequence" in ds:
        out["roi_names"] = [str(r.ROIName) for r in ds.StructureSetROISequence]
    if "BeamSequence" in ds:
        out["n_beams"] = len(ds.BeamSequence)
    if "SegmentSequence" in ds:
        out["segment_labels"] = [str(s.SegmentLabel) for s in ds.SegmentSequence]
        out["segmentation_type"] = text(ds.get("SegmentationType"))
    if "ContentSequence" in ds:
        out["n_content_items"] = len(ds.ContentSequence)
    if "WaveformSequence" in ds:
        out["n_waveforms"] = len(ds.WaveformSequence)
    return out


def main():
    root = os.path.join(sys.argv[1] if len(sys.argv) > 1 else default_dir(),
                        "conformance")
    if not os.path.isdir(root):
        sys.exit(f"{root} not found: run Rscript tools/download_fixtures.R first")
    result = {}
    for name in sorted(os.listdir(root)):
        if name.endswith(".dcm"):
            result[name[:-4]] = record(os.path.join(root, name))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w") as fh:
        json.dump({"pydicom": pydicom.__version__, "files": result}, fh,
                  indent=1, sort_keys=True, ensure_ascii=False)
        fh.write("\n")
    print(f"wrote {OUT} ({len(result)} files)")


if __name__ == "__main__":
    main()
