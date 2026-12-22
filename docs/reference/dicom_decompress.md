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
