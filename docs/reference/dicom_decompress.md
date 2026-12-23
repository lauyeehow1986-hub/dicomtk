# Decompress an Encapsulated DICOM File

Decompresses an encapsulated DICOM file into standard Explicit VR Little
Endian (`1.2.840.10008.1.2.1`) uncompressed DICOM.

## Usage

``` r
dicom_decompress(
  path,
  out_path = tempfile(fileext = ".dcm"),
  backend = c("auto", "native", "library", "cli")
)
```

## Arguments

- path:

  Input compressed DICOM file path.

- out_path:

  Output uncompressed DICOM file path. Defaults to a temporary `.dcm`
  file.

- backend:

  Decoder to use: `"auto"` (default; native, then DCMTK library, then
  DCMTK command-line tools), `"native"`, `"library"`, or `"cli"`.

## Value

Invisibly returns `out_path`.

## Details

The decoder is chosen from the file's transfer syntax:

- **Native** (always available): RLE Lossless (`1.2.840.10008.1.2.5`),
  Deflated Explicit VR (`1.2.840.10008.1.2.1.99`) and files that are
  already uncompressed.

- **Native, with OpenJPEG**: when `dicomtk` was compiled against
  OpenJPEG, JPEG 2000 (`.4.90`, `.4.91`) is also decoded in-process, and
  with OpenJPEG \>= 2.5.0 so is HTJ2K (`.4.201`, `.4.202`, `.4.203`).
  See *JPEG 2000 and HTJ2K* below.

- **DCMTK library**: when `dicomtk` was compiled against DCMTK (see
  [`dicom_codecs()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md)),
  any transfer syntax with a registered DCMTK decoder, e.g. JPEG
  Baseline/Extended/Lossless and JPEG-LS, is decoded in-process.

- **DCMTK command-line tools**: otherwise the DCMTK installation on your
  system is used (`dcmdjpeg` for JPEG, `dcmdjpls` for JPEG-LS, `dcmdrle`
  for RLE, `dcmconv` for Deflated). Binaries are looked up in
  `getOption("dicomtk.dcmtk_bin")`, then the `DCMTK_BIN` environment
  variable, then the `PATH`.

So JPEG-compressed images decode with whatever your DCMTK supports.

## JPEG 2000 and HTJ2K

DCMTK's own JPEG 2000 module (`dcmjp2k`) is a commercial OFFIS product
and is not part of the open-source toolkit, so installing DCMTK does
*not* give you `.4.90`/`.4.91`. `dicomtk` uses
[OpenJPEG](https://www.openjpeg.org) (BSD-2-Clause) instead, as an
optional build-time dependency. It decodes all of these and encodes
`.4.90`/`.4.91`.

Install OpenJPEG, then reinstall `dicomtk` **from source** so
`configure` picks it up:

- macOS: `brew install openjpeg`

- Debian/Ubuntu: `apt install libopenjp2-7-dev`

- Fedora/RHEL: `dnf install openjpeg2-devel`

- Windows (Rtools): `pacman -S mingw-w64-ucrt-x86_64-openjpeg2`

`configure` finds it via `pkg-config`, failing that by searching the
usual prefixes; `OPENJPEG_CFLAGS` and `OPENJPEG_LIBS` override the
search, and `DICOMTK_DISABLE_OPENJPEG=1` skips it. Check the result with
`dicom_capabilities(c("jpeg2000", "htj2k"))`.

## See also

[`dicom_codecs()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md)
to list which transfer syntaxes can be decoded.

## Examples

``` r
dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")
rle_file <- dicom_compress(dcm_file)
dec_file <- dicom_decompress(rle_file)
is_dicom(dec_file)
#> [1] TRUE
unlink(c(rle_file, dec_file))
```
