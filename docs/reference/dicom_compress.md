# Compress a DICOM File (RLE or JPEG 2000)

Compresses native uncompressed pixel data into an encapsulated DICOM
transfer syntax.

## Usage

``` r
dicom_compress(
  path,
  out_path = tempfile(fileext = ".dcm"),
  method = c("rle", "j2k", "j2k_lossy"),
  ratio = 10
)
```

## Arguments

- path:

  Input DICOM file path. Must hold uncompressed pixel data; decompress
  an already-encapsulated file first.

- out_path:

  Output compressed DICOM file path. Defaults to a temporary `.dcm`
  file.

- method:

  Compression method: `"rle"` (default), `"j2k"` or `"j2k_lossy"`.

- ratio:

  Target compression ratio for `method = "j2k_lossy"`; a number greater
  than 1, where 10 means roughly a tenth of the original size. Ignored
  by the lossless methods.

## Value

Invisibly returns `out_path`.

## Details

Available methods:

- `"rle"` (default): RLE Lossless (`1.2.840.10008.1.2.5`, DICOM PS3.5
  Annex G). Always available.

- `"j2k"`: JPEG 2000 Image Compression (Lossless Only),
  `1.2.840.10008.1.2.4.90`, using the reversible 5/3 wavelet.

- `"j2k_lossy"`: JPEG 2000 Image Compression, `1.2.840.10008.1.2.4.91`,
  using the irreversible 9/7 wavelet at the compression ratio given by
  `ratio`.

Both JPEG 2000 methods need `dicomtk` to have been compiled against
OpenJPEG; check with `dicom_capabilities("jpeg2000")` and see
[`dicom_decompress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md)
for how to install it. There is no HTJ2K method: OpenJPEG decodes HTJ2K
but cannot encode it.

For three-sample `RGB` images the JPEG 2000 methods apply the
multi-component transform, so the output's Photometric Interpretation
becomes `YBR_RCT` (lossless) or `YBR_ICT` (lossy), as DICOM PS3.5 A.4.4
requires.
[`dicom_decompress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md)
converts it back to `RGB`. Lossy output also sets Lossy Image
Compression (0028,2110), its ratio (0028,2112) and method (0028,2114),
and is a new image: it gets its own SOP Instance UID and an Image Type
of `DERIVED`.

## See also

[`dicom_decompress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md),
[`dicom_codecs()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md),
[`dicom_capabilities()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_capabilities.md)

## Examples

``` r
dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")
rle_file <- dicom_compress(dcm_file)
file.exists(rle_file)
#> [1] TRUE
unlink(rle_file)

# JPEG 2000, when this build has OpenJPEG:
if (dicom_capabilities("jpeg2000")) {
  j2k_file <- dicom_compress(dcm_file, method = "j2k")
  back <- dicom_decompress(j2k_file)
  identical(
    as.numeric(read_dicom_pixels(back, rescale = FALSE)),
    as.numeric(read_dicom_pixels(dcm_file, rescale = FALSE))
  )
  unlink(c(j2k_file, back))
}
```
