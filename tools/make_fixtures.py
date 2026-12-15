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
    ds.file_meta.MediaStorageSOPInstanceUID = generate_uid()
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


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    transfer_syntax_variants()
    mono32_pair()
    charset_fixtures()
    (OUT / "expected.json").write_text(
        json.dumps(EXPECTED, indent=1, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    total = sum(p.stat().st_size for p in OUT.iterdir())
    print(f"Wrote {len(EXPECTED)} fixtures to {OUT} ({total / 1024:.1f} KiB)")


if __name__ == "__main__":
    main()
