# Extract Pixel Data from a DICOM File

Reads and decodes 8-bit, 16-bit, or 32-bit monochrome or RGB pixel data
(including RLE-compressed frames) directly into an R matrix or array,
applying Modality LUT (`RescaleSlope` and `RescaleIntercept`) when
`rescale = TRUE`.

## Usage

``` r
read_dicom_pixels(path, frame = 0L, rescale = TRUE, as_rgb = TRUE)
```

## Arguments

- path:

  Path to a single DICOM file.

- frame:

  Integer frame number (1-indexed). Use `0` (default) to read all
  frames.

- rescale:

  Logical. Apply `RescaleSlope` and `RescaleIntercept` to convert stored
  pixel values to modality units (e.g., Hounsfield Units for CT).
  Default is `TRUE`.

- as_rgb:

  Logical. Convert colour images to RGB: `YBR_FULL` and `YBR_FULL_422`
  are converted with the ITU-R BT.601 full-range equations and
  `PALETTE COLOR` indices are mapped through the palette lookup tables
  (returning `[rows, cols, 3]`). Default is `TRUE`. With `FALSE` the
  stored values are returned (`YBR_FULL_422` is still upsampled to one
  Y/Cb/Cr triple per pixel).

## Value

A numeric matrix `[rows, cols]` (for single-frame monochrome) or 3D/4D
array `[rows, cols, frames/channels]` with class `"dicom_pixels"` and
DICOM imaging metadata attached as attributes. Attribute `photometric`
is the colour space of the returned values (`"RGB"` after conversion)
and `stored_photometric` the file's Photometric Interpretation.

## Details

Supported native encodings: `BitsAllocated` 1 (bit-packed, frames packed
back to back), 8, 16 and 32, signed or unsigned, any
`BitsStored`/`HighBit`, either planar configuration, and Little or Big
Endian byte order.

## Examples

``` r
dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")
px <- read_dicom_pixels(dcm_file)
dim(px)
#> [1] 512 512
```
