#!/usr/bin/env python3
"""Generate the small DICOM conformance fixtures in inst/extdata/fixtures.

Every fixture is derived from the package's own inst/extdata/example.dcm or
synthesised here, so no third-party data is redistributed. Expected values are
decoded with pydicom (an independent implementation) and written to
expected.json, which tests/testthat/test-fixtures-*.R compare against.

Requirements: Python 3 with pydicom >= 3 and numpy, and the DCMTK
command-line tools (dcmconv) on the PATH.

Usage (from the package root):
    python3 tools/make_fixtures.py [out_dir]
"""

import json
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np
import pydicom
from pydicom.dataset import Dataset, FileMetaDataset
from pydicom.sequence import Sequence
from pydicom.uid import (
    ExplicitVRBigEndian,
    ExplicitVRLittleEndian,
    generate_uid,
)

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "inst" / "extdata" / "example.dcm"
OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "inst" / "extdata" / "fixtures"

EXPECTED = {}
_UID_COUNTER = [0]


def fixture_uid():
    """Deterministic UIDs so regenerating fixtures does not change them."""
    _UID_COUNTER[0] += 1
    return generate_uid(entropy_srcs=["dicomtk-fixture", str(_UID_COUNTER[0])])


def dcmconv(args, src, dst):
    exe = shutil.which("dcmconv")
    if exe is None:
        sys.exit("dcmconv (DCMTK) is required on the PATH")
    subprocess.run([exe, *args, str(src), str(dst)], check=True)


def record(name, ds_path, **extra):
    """Record pydicom's view of a fixture in expected.json."""
    ds = pydicom.dcmread(ds_path, force=True)
    stream_ts = extra.pop("stream_ts", None)
    if stream_ts is not None:
        # Files without File Meta Information: tell pydicom how to decode.
        ds.file_meta = FileMetaDataset()
        ds.file_meta.TransferSyntaxUID = stream_ts
    entry = {"description": extra.pop("description", "")}
    if "PixelData" in ds:
        arr = np.asarray(ds.pixel_array)
        # pydicom puts frames first; read_dicom_pixels() returns
        # [rows, cols, (samples), (frames)] in column-major order.
        if int(getattr(ds, "NumberOfFrames", 1) or 1) > 1:
            arr = np.moveaxis(arr, 0, -1)
        entry["dim"] = list(arr.shape)
        entry["pixels"] = arr.flatten(order="F").tolist()
    entry.update(extra)
    EXPECTED[name] = entry


def base_ct32():
    """32x32 crop of example.dcm (signed 16-bit CT), Explicit VR Little Endian."""
    ds = pydicom.dcmread(SRC)
    arr = ds.pixel_array[240:272, 240:272].copy()
    ds.Rows, ds.Columns = arr.shape
    ds.PixelData = arr.astype(arr.dtype.newbyteorder("<")).tobytes()
    ds.file_meta.TransferSyntaxUID = ExplicitVRLittleEndian
    return ds


def transfer_syntax_variants():
    ref = OUT / "ct32_explicit_le.dcm"
    base_ct32().save_as(ref, enforce_file_format=True)
    record("ct32_explicit_le.dcm", ref, description="Explicit VR Little Endian reference",
           transfer_syntax="1.2.840.10008.1.2.1")

    variants = {
        "ct32_implicit_le.dcm": (["+ti"], "1.2.840.10008.1.2", "Implicit VR Little Endian"),
        "ct32_big_endian.dcm": (["+tb"], "1.2.840.10008.1.2.2", "Explicit VR Big Endian"),
        "ct32_deflate.dcm": (["+td"], "1.2.840.10008.1.2.1.99", "Deflated Explicit VR Little Endian"),
        "ct32_no_meta_implicit.dcm": (["-F", "+ti"], "1.2.840.10008.1.2", "No preamble/meta, Implicit VR LE"),
        "ct32_no_meta_explicit.dcm": (["-F", "+te"], "1.2.840.10008.1.2.1", "No preamble/meta, Explicit VR LE"),
        "ct32_no_meta_big_endian.dcm": (["-F", "+tb"], "1.2.840.10008.1.2.2", "No preamble/meta, Explicit VR BE"),
    }
    for name, (args, ts, desc) in variants.items():
        dcmconv(args, ref, OUT / name)
        no_meta = "-F" in args
        record(name, OUT / name, description=desc, transfer_syntax=ts,
               stream_ts=ts if no_meta else None)


def mono32_pair():
    """Unsigned 32-bit monochrome with values > 2^16, in LE and BE."""
    rng = np.random.default_rng(1)
    arr = rng.integers(0, 2**31, size=(6, 5), dtype=np.uint32)
    arr[0, 0] = 0x01020304
    for name, ts, dtype in (
        ("mono32_le.dcm", ExplicitVRLittleEndian, "<u4"),
        ("mono32_big_endian.dcm", ExplicitVRBigEndian, ">u4"),
    ):
        ds = minimal_image(arr.shape, samples=1, bits=32, photometric="MONOCHROME2")
        ds.file_meta.TransferSyntaxUID = ts
        ds.PixelData = arr.astype(dtype).tobytes()
        ds["PixelData"].VR = "OW"
        ds.save_as(OUT / name, enforce_file_format=True)
        record(name, OUT / name, description=f"32-bit unsigned, {ts.name}")


def minimal_image(shape, samples, bits, photometric, signed=False):
    ds = Dataset()
    ds.file_meta = FileMetaDataset()
    ds.file_meta.MediaStorageSOPClassUID = "1.2.840.10008.5.1.4.1.1.7"
    ds.file_meta.MediaStorageSOPInstanceUID = fixture_uid()
    ds.SOPClassUID = ds.file_meta.MediaStorageSOPClassUID
    ds.SOPInstanceUID = ds.file_meta.MediaStorageSOPInstanceUID
    ds.Modality = "OT"
    ds.PatientName = "Fixture^Synthetic"
    ds.PatientID = "FIXTURE"
    ds.Rows, ds.Columns = shape[0], shape[1]
    ds.SamplesPerPixel = samples
    ds.PhotometricInterpretation = photometric
    ds.BitsAllocated = bits
    ds.BitsStored = bits
    ds.HighBit = bits - 1
    ds.PixelRepresentation = 1 if signed else 0
    if samples > 1:
        ds.PlanarConfiguration = 0
    return ds


# Patient names per character set (pydicom encodes them per PS3.5 6.1).
CHARSETS = {
    "chr_latin1.dcm": ("ISO_IR 100", "Buc^Jérôme", "ISO 8859-1 (French)"),
    "chr_german.dcm": ("ISO_IR 100", "Äneas^Rüdiger", "ISO 8859-1 (German)"),
    "chr_cyrillic.dcm": ("ISO_IR 144", "Люкceмбypг", "ISO 8859-5 (Russian)"),
    "chr_greek.dcm": ("ISO_IR 126", "Διονυσιος", "ISO 8859-7 (Greek)"),
    "chr_hebrew.dcm": ("ISO_IR 138", "שרון^דבורה", "ISO 8859-8 (Hebrew)"),
    "chr_arabic.dcm": ("ISO_IR 127", "قباني^لنزار", "ISO 8859-6 (Arabic)"),
    "chr_utf8.dcm": ("ISO_IR 192", "Wang^XiaoDong=王^小東", "UTF-8"),
    "chr_gb18030.dcm": ("GB18030", "Wang^XiaoDong=王^小东", "GB18030"),
    "chr_jis_x0208.dcm": (["", "ISO 2022 IR 87"],
                          "Yamada^Tarou=山田^太郎=やまだ^たろう",
                          "ISO 2022 IR 87 (Japanese kanji, escape sequences)"),
    "chr_jis_kana.dcm": (["ISO 2022 IR 13", "ISO 2022 IR 87"],
                         "ﾔﾏﾀﾞ^ﾀﾛｳ=山田^太郎=やまだ^たろう",
                         "ISO 2022 IR 13 + IR 87 (Japanese half-width katakana + kanji)"),
    "chr_korean.dcm": (["", "ISO 2022 IR 149"], "Hong^Gildong=洪^吉洞=홍^길동",
                       "ISO 2022 IR 149 (Korean)"),
}


def charset_fixtures():
    for name, (charset, pn, desc) in CHARSETS.items():
        ds = minimal_image((2, 2), 1, 8, "MONOCHROME2")
        ds.SpecificCharacterSet = charset
        ds.PatientName = pn
        ds.StudyDescription = pn.split("=")[0].replace("^", " ")
        ds.file_meta.TransferSyntaxUID = ExplicitVRLittleEndian
        ds.PixelData = bytes(4)
        ds.save_as(OUT / name, enforce_file_format=True)
        back = pydicom.dcmread(OUT / name)
        assert str(back.PatientName) == pn, (name, str(back.PatientName), pn)
        record(name, OUT / name, description=desc,
               PatientName=pn, StudyDescription=str(back.StudyDescription))

    # A sequence item with its own Specific Character Set (PS3.5 6.1.2.5.4).
    ds = minimal_image((2, 2), 1, 8, "MONOCHROME2")
    ds.SpecificCharacterSet = "ISO_IR 192"
    ds.PatientName = "Müller^Jürgen"
    item = Dataset()
    item.SpecificCharacterSet = ["ISO 2022 IR 13", "ISO 2022 IR 87"]
    item.PatientName = "ﾔﾏﾀﾞ^ﾀﾛｳ=山田^太郎=やまだ^たろう"
    ds.OtherPatientIDsSequence = Sequence([item])
    ds.file_meta.TransferSyntaxUID = ExplicitVRLittleEndian
    ds.PixelData = bytes(4)
    ds.save_as(OUT / "chr_sequence_override.dcm", enforce_file_format=True)
    record("chr_sequence_override.dcm", OUT / "chr_sequence_override.dcm",
           description="UTF-8 data set with an ISO 2022 Japanese sequence item",
           PatientName="Müller^Jürgen",
           ItemPatientName="ﾔﾏﾀﾞ^ﾀﾛｳ=山田^太郎=やまだ^たろう")

    # Non-ASCII bytes but no Specific Character Set: decoded as ISO 8859-1.
    ds = minimal_image((2, 2), 1, 8, "MONOCHROME2")
    ds.file_meta.TransferSyntaxUID = ExplicitVRLittleEndian
    ds.PatientName = "PLACEHOLDER"
    ds.PixelData = bytes(4)
    path = OUT / "chr_undeclared_latin1.dcm"
    ds.save_as(path, enforce_file_format=True)
    # Same 12-byte length as the padded placeholder, so lengths stay valid.
    raw = path.read_bytes().replace(b"PLACEHOLDER ", "Buc^Jérôme".encode("latin-1") + b"  ")
    assert len(raw) == path.stat().st_size
    path.write_bytes(raw)
    EXPECTED["chr_undeclared_latin1.dcm"] = {
        "description": "Latin-1 bytes without (0008,0005): decoded as ISO 8859-1",
        "PatientName": "Buc^Jérôme",
    }


def save(ds, name, description, ts=ExplicitVRLittleEndian, **extra):
    ds.file_meta.TransferSyntaxUID = ts
    ds.save_as(OUT / name, enforce_file_format=True)
    record(name, OUT / name, description=description, **extra)


def rgb_image(rows=6, cols=8):
    r, c = np.mgrid[0:rows, 0:cols]
    return np.stack([r * 40 + 5, c * 30 + 3, (r * 7 + c * 11) % 256], axis=-1).astype(np.uint8)


def colour_fixtures():
    from pydicom.pixels import convert_color_space

    rgb = rgb_image()
    for planar in (0, 1):
        ds = minimal_image(rgb.shape, 3, 8, "RGB")
        ds.PlanarConfiguration = planar
        data = rgb if planar == 0 else np.moveaxis(rgb, -1, 0)
        ds.PixelData = np.ascontiguousarray(data).tobytes()
        save(ds, f"rgb8_planar{planar}.dcm", f"8-bit RGB, PlanarConfiguration {planar}")
    dcmconv(["+tb"], OUT / "rgb8_planar0.dcm", OUT / "rgb8_big_endian.dcm")
    record("rgb8_big_endian.dcm", OUT / "rgb8_big_endian.dcm",
           description="8-bit RGB, Explicit VR Big Endian")

    ybr = convert_color_space(rgb, "RGB", "YBR_FULL")
    ds = minimal_image(rgb.shape, 3, 8, "YBR_FULL")
    ds.PixelData = ybr.tobytes()
    save(ds, "ybr_full.dcm", "8-bit YBR_FULL (pydicom converts to RGB)")

    # YBR_FULL_422: Y1 Y2 Cb Cr per horizontal pixel pair (chroma averaged).
    y = ybr[..., 0]
    cb = ybr[..., 1].reshape(ybr.shape[0], -1, 2).mean(axis=2).round().astype(np.uint8)
    cr = ybr[..., 2].reshape(ybr.shape[0], -1, 2).mean(axis=2).round().astype(np.uint8)
    packed = np.stack([y[:, 0::2], y[:, 1::2], cb, cr], axis=-1)
    ds = minimal_image(rgb.shape, 3, 8, "YBR_FULL_422")
    ds.PixelData = packed.tobytes()
    save(ds, "ybr_full_422.dcm", "8-bit uncompressed YBR_FULL_422 (pydicom converts to RGB)")


def palette_fixtures():
    idx = (np.arange(48, dtype=np.uint16).reshape(6, 8) * 5) % 256
    ramp = np.arange(256)
    luts16 = [(ramp * 257).astype("<u2"), ((255 - ramp) * 257).astype("<u2"),
              ((ramp * 3) % 256 * 257).astype("<u2")]
    cases = {
        "palette_lut16.dcm": ([256, 0, 16], [l.tobytes() for l in luts16], "16-bit LUT entries"),
        "palette_lut8.dcm": ([256, 0, 8], [(l // 257).astype(np.uint8).tobytes() for l in luts16],
                             "8-bit LUT entries (one byte each)"),
        # 200 entries starting at index 10: values outside are clamped.
        "palette_offset.dcm": ([200, 10, 16], [l[:200].tobytes() for l in luts16],
                               "LUT with first mapped value 10 and 200 entries"),
    }
    for name, (desc, data, text) in cases.items():
        ds = minimal_image(idx.shape, 1, 8, "PALETTE COLOR")
        ds.PixelData = idx.astype(np.uint8).tobytes()
        for ch, colour in enumerate(("Red", "Green", "Blue")):
            setattr(ds, f"{colour}PaletteColorLookupTableDescriptor", desc)
            ds[f"{colour}PaletteColorLookupTableDescriptor"].VR = "US"
            setattr(ds, f"{colour}PaletteColorLookupTableData", data[ch])
        ds.file_meta.TransferSyntaxUID = ExplicitVRLittleEndian
        ds.save_as(OUT / name, enforce_file_format=True)
        from pydicom.pixels import apply_color_lut
        back = pydicom.dcmread(OUT / name)
        rgb = apply_color_lut(back.pixel_array, back)
        EXPECTED[name] = {"description": f"PALETTE COLOR, {text}",
                          "dim": list(rgb.shape),
                          "pixels": rgb.flatten(order="F").tolist(),
                          "indices": back.pixel_array.flatten(order="F").tolist()}


def bit_depth_fixtures():
    from pydicom.pixels import pack_bits

    rng = np.random.default_rng(7)
    # Unused high bits set to junk must be masked off.
    raw8 = rng.integers(0, 256, size=(5, 6), dtype=np.uint8) | 0xC0
    ds = minimal_image(raw8.shape, 1, 8, "MONOCHROME2")
    ds.BitsStored, ds.HighBit = 6, 5
    ds.PixelData = raw8.tobytes()
    save(ds, "mono8_bits6.dcm", "8-bit allocated, 6 stored, junk in unused bits")

    raw16 = (rng.integers(0, 4096, size=(5, 6)) | 0xF000).astype("<u2")
    ds = minimal_image(raw16.shape, 1, 16, "MONOCHROME2")
    ds.BitsStored, ds.HighBit = 12, 11
    ds.PixelData = raw16.tobytes()
    save(ds, "mono16_bits12.dcm", "16-bit allocated, 12 stored unsigned, junk in unused bits")

    vals = rng.integers(-2048, 2048, size=(5, 6))
    raw = ((vals & 0x0FFF) | 0x5000).astype("<u2")
    ds = minimal_image(vals.shape, 1, 16, "MONOCHROME2", signed=True)
    ds.BitsStored, ds.HighBit = 12, 11
    ds.PixelData = raw.tobytes()
    save(ds, "mono16_signed12.dcm", "16-bit allocated, 12 stored signed, junk in unused bits")

    s32 = rng.integers(-2**31, 2**31 - 1, size=(4, 5)).astype("<i4")
    ds = minimal_image(s32.shape, 1, 32, "MONOCHROME2", signed=True)
    ds.PixelData = s32.tobytes()
    ds["PixelData"].VR = "OW"
    save(ds, "mono32_signed.dcm", "32-bit signed")

    frames = rng.integers(0, 4096, size=(3, 4, 5)).astype("<u2")
    ds = minimal_image(frames.shape[1:], 1, 16, "MONOCHROME2")
    ds.NumberOfFrames = 3
    ds.PixelData = frames.tobytes()
    save(ds, "mono16_3frames.dcm", "16-bit, 3 frames")

    # 1-bit, 3 frames of 5x7 = 35 bits: frames are NOT byte aligned.
    bits = rng.integers(0, 2, size=(3, 5, 7)).astype(np.uint8)
    bits[:, 0, 0] = 1
    ds = minimal_image(bits.shape[1:], 1, 1, "MONOCHROME2")
    ds.NumberOfFrames = 3
    ds.PixelData = pack_bits(bits)
    save(ds, "bits1_3frames.dcm", "1-bit, 3 frames of 5x7 packed back to back")


def seg_fixture():
    try:
        import highdicom as hd
    except ImportError:
        print("highdicom not installed: skipping SEG fixture")
        return
    base = pydicom.dcmread(SRC)
    arr = base.pixel_array[240:271, 240:270]
    sources = []
    for k in range(3):
        ds = pydicom.dcmread(SRC)
        ds.Rows, ds.Columns = arr.shape
        ds.PixelData = arr.astype("<i2").tobytes()
        ds.file_meta.TransferSyntaxUID = ExplicitVRLittleEndian
        ds.SOPInstanceUID = fixture_uid()
        ds.InstanceNumber = k + 1
        pos = [float(v) for v in ds.ImagePositionPatient]
        ds.ImagePositionPatient = [pos[0], pos[1], pos[2] + 5.0 * k]
        sources.append(ds)
    mask = np.zeros((3, *arr.shape), dtype=bool)
    mask[0, 2:9, 3:7] = True
    mask[1, 10:20, 5:25] = True
    mask[2, 0:31:3, 0:30:2] = True
    desc = hd.seg.SegmentDescription(
        segment_number=1,
        segment_label="Lesion",
        segmented_property_category=hd.sr.CodedConcept("49755003", "SCT", "Morphologically Altered Structure"),
        segmented_property_type=hd.sr.CodedConcept("108369006", "SCT", "Neoplasm"),
        algorithm_type=hd.seg.SegmentAlgorithmTypeValues.MANUAL,
    )
    seg = hd.seg.Segmentation(
        source_images=sources, pixel_array=mask,
        segmentation_type=hd.seg.SegmentationTypeValues.BINARY,
        segment_descriptions=[desc], series_instance_uid=fixture_uid(),
        series_number=99, sop_instance_uid=fixture_uid(), instance_number=1,
        manufacturer="dicomtk-fixtures", manufacturer_model_name="make_fixtures.py",
        software_versions="1", device_serial_number="0",
        transfer_syntax_uid=ExplicitVRLittleEndian,
    )
    seg.save_as(OUT / "seg_binary_31x30.dcm")
    record("seg_binary_31x30.dcm", OUT / "seg_binary_31x30.dcm",
           description="highdicom binary SEG, 3 frames of 31x30 (frames not byte aligned)",
           segment_labels=["Lesion"])


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    transfer_syntax_variants()
    mono32_pair()
    charset_fixtures()
    colour_fixtures()
    palette_fixtures()
    bit_depth_fixtures()
    seg_fixture()
    (OUT / "expected.json").write_text(
        json.dumps(EXPECTED, indent=1, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    total = sum(p.stat().st_size for p in OUT.iterdir())
    print(f"Wrote {len(EXPECTED)} fixtures to {OUT} ({total / 1024:.1f} KiB)")


if __name__ == "__main__":
    main()
