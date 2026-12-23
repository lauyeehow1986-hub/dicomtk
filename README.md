# dicomtk: Comprehensive 'DICOM' Toolkit for Medical Imaging in R <img src="man/figures/logo.png" align="right" height="150" alt="dicomtk hex logo" />

<!-- badges: start -->
[![R-CMD-check](https://github.com/lauyeehow1986-hub/dicomtk/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/lauyeehow1986-hub/dicomtk/actions/workflows/R-CMD-check.yaml)
[![Sync Upstream DCMTK](https://github.com/lauyeehow1986-hub/dicomtk/actions/workflows/sync-upstream-dcmtk.yaml/badge.svg)](https://github.com/lauyeehow1986-hub/dicomtk/actions/workflows/sync-upstream-dcmtk.yaml)
[![R-universe](https://lauyeehow1986-hub.r-universe.dev/badges/:name)](https://lauyeehow1986-hub.r-universe.dev)
<!-- badges: end -->

`dicomtk` (`0.7.0`) is the core R package of the four-package **dicomtk** imaging ecosystem (`dicomtk`, [`dicomtk.ai`](https://lauyeehow1986-hub.github.io/dicomtk.ai/), [`dicomtk.server`](https://lauyeehow1986-hub.github.io/dicomtk.server/), [`dicomtk.fl`](https://lauyeehow1986-hub.github.io/dicomtk.fl/)). It is synchronized with **OFFIS DCMTK 3.7.1 (PS 3.6-2026d)** and powered by a **bundled C++17 / Rcpp engine** requiring zero external installation.

---

## Installation

Install pre-compiled binaries or source directly from [R-Universe](https://lauyeehow1986-hub.r-universe.dev):

```r
install.packages(
  "dicomtk",
  repos = c(
    "https://lauyeehow1986-hub.r-universe.dev",
    "https://cloud.r-project.org"
  )
)
```

Or install from GitHub:

```r
remotes::install_github("lauyeehow1986-hub/dicomtk")
```

### Optional: JPEG 2000 and HTJ2K support

`dicomtk` decodes uncompressed, Deflated and RLE Lossless pixel data out of
the box, and JPEG / JPEG-LS through DCMTK. **JPEG 2000 and HTJ2K need one
extra system library**, because DCMTK's own JPEG 2000 module (`dcmjp2k`) is a
commercial OFFIS product and is not part of the open-source toolkit.
`dicomtk` uses [OpenJPEG](https://www.openjpeg.org) (BSD-2-Clause) instead.

| Transfer syntax | UID | Needs |
|---|---|---|
| JPEG 2000 Lossless / JPEG 2000 | `1.2.840.10008.1.2.4.90` / `.91` | OpenJPEG |
| HTJ2K Lossless / RPCL / HTJ2K | `1.2.840.10008.1.2.4.201` / `.202` / `.203` | OpenJPEG **>= 2.5.0** |

Install OpenJPEG first:

```sh
brew install openjpeg                       # macOS
sudo apt install libopenjp2-7-dev           # Debian / Ubuntu
sudo dnf install openjpeg2-devel            # Fedora / RHEL
pacman -S mingw-w64-ucrt-x86_64-openjpeg2   # Windows, in the Rtools shell
```

then **reinstall `dicomtk` from source** so its `configure` script picks the
library up (a pre-built binary will not have it compiled in):

```r
install.packages("dicomtk", type = "source")
# or: remotes::install_github("lauyeehow1986-hub/dicomtk")
```

`configure` finds OpenJPEG with `pkg-config`, and failing that by searching
the usual install prefixes. To point it somewhere specific, or to opt out:

```sh
OPENJPEG_CFLAGS="-I/opt/openjpeg/include/openjpeg-2.5" \
OPENJPEG_LIBS="-L/opt/openjpeg/lib -lopenjp2" R CMD INSTALL .

DICOMTK_DISABLE_OPENJPEG=1 R CMD INSTALL .   # build without it
```

#### Checking that it worked

`dicom_capabilities()` reports what this build can do, and `dicom_codecs()`
breaks it down per transfer syntax:

```r
library(dicomtk)

dicom_capabilities(c("jpeg2000", "htj2k"))
#> jpeg2000    htj2k
#>     TRUE     TRUE

dicom_info()[, c("openjpeg_version", "htj2k")]
#> # A tibble: 1 x 2
#>   openjpeg_version htj2k
#>   <chr>            <lgl>
#> 1 2.5.4            TRUE

subset(dicom_codecs(), grepl("4\\.(90|91|20)", transfer_syntax),
       c(transfer_syntax, name, decodable))
```

If `jpeg2000` is `FALSE`, OpenJPEG was not found at build time. If `htj2k`
alone is `FALSE`, OpenJPEG is older than 2.5.0. In both cases
`dicom_decompress()` says so and tells you what to install.

Both are also covered by the test suite, which skips these transfer syntaxes
when no decoder is present. To make a missing codec a **failure** instead of a
skip — useful in CI, where a silent skip looks green — set:

```sh
DICOMTK_REQUIRE_CODECS=jpeg2000,htj2k Rscript -e 'testthat::test_local()'
```

---

## How to Use `dicomtk`

### 1. Read Headers, 3D Volumes & Coordinate Transforms
```r
library(dicomtk)
library(dplyr)

dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")

# Read DICOM metadata as a tidy tibble
read_dicom(dcm_file) |>
  filter(group == "0028") |>
  select(tag, vr, keyword, value)

# Synthesize a 3D multi-slice phantom & reconstruct a 3D dicom_volume (LPS/RAS)
tmp_dir <- tempfile("phantom_")
dicom_synthesize("CT", slices = 16, out_dir = tmp_dir)
vol <- read_dicom_volume(tmp_dir)
ras_vol <- to_ras(vol)
voxel_to_world(vol, c(1, 1, 1))
```

### 2. Regulatory-Grade De-Identification (PS 3.15, Pixel Cleaning & Defacing)
```r
kp <- dicom_key_provider("my-consortium-hmac-key")
out_deid <- tempfile("deid_")

# Jurisdiction-aware de-identification (HIPAA, GDPR, PDPA, or custom profile)
res <- dicom_deid(
  tmp_dir,
  out_dir = out_deid,
  jurisdiction = "HIPAA",
  key = kp,
  verify = TRUE
)

# Check residual re-identification risk & verify cryptographic attestation
dicom_deid_risk(out_deid)
dicom_verify_attestation(res$attestation)
```

### 3. Segmentation (`DICOM-SEG`), Radiotherapy (`RTSTRUCT`/`RTDOSE`/`DVH`) & `TID 1500` SR
```r
# Convert 3D mask to dicom_seg and RTSTRUCT
mask <- array(0L, dim = dim(vol$voxels))
mask[20:40, 20:40, 4:12] <- 1L
seg <- dicom_seg(mask, reference = vol, labels = "Lesion")
rt <- seg_to_rtstruct(seg, reference = vol)

# Compute Dose-Volume Histogram (DVH) and TID 1500 Measurement Report
# dvh <- dicom_dvh(rtdose, seg)
# sr <- dicom_sr_tid1500(seg, reference = vol)
```

### 4. Deep Learning Dataset Export (`nnU-Net`, `MONAI`, `RO-Crate`) & QC
```r
# Resample to isotropic spacing and check automated image QC
iso_vol <- volume_resample(vol, spacing = c(1.5, 1.5, 1.5))
qc <- dicom_image_qc(iso_vol)

# Export patient-level train/val splits for nnU-Net v2 or MONAI
# export_nnunet(...) / export_monai(...)
```

### 5. Interoperability: DICOMweb, HL7 FHIR, DuckDB Index & OMOP `MI-CDM`
```r
# Build a normalized DuckDB archive index & export OMOP MI-CDM tables
idx <- dicom_index_build(out_deid)
occ <- to_omop_image_occurrence(idx)
```

### 6. Whole-Slide Imaging (WSI) Pyramids & Supplement 222 Annotations
```r
# Synthesize or read a multi-resolution WSI pyramid & stitch a region
wsi_dir <- tempfile("wsi_")
dicom_synthesize_wsi(out_dir = wsi_dir)
pyr <- read_dicom_wsi_pyramid(wsi_dir)
region <- wsi_stitch_region(pyr, level = 1L, x = 1L, y = 1L, width = 64L, height = 64L)
```

### 7. Compressed Pixel Data (RLE, JPEG, JPEG 2000, HTJ2K)
```r
# What can this build decode?
dicom_capabilities(c("rle", "jpeg", "jpeg_ls", "jpeg2000", "htj2k"))
dicom_codecs()

# Decompress any supported transfer syntax to Explicit VR Little Endian
plain <- dicom_decompress(compressed_file)

# Compress: RLE Lossless, JPEG 2000 lossless, or JPEG 2000 lossy
rle  <- dicom_compress(dcm_file, method = "rle")
j2k  <- dicom_compress(dcm_file, method = "j2k")                  # 1.2.840.10008.1.2.4.90
lossy <- dicom_compress(dcm_file, method = "j2k_lossy", ratio = 10) # ...4.91

# Lossless round-trips are bit-exact
identical(
  as.numeric(read_dicom_pixels(dicom_decompress(j2k), rescale = FALSE)),
  as.numeric(read_dicom_pixels(dcm_file, rescale = FALSE))
)
```

JPEG 2000 compression needs OpenJPEG (see
[Installation](#optional-jpeg-2000-and-htj2k-support)). HTJ2K is **decode
only** — OpenJPEG has no HTJ2K encoder.

### 8. Documentation & Vignettes
Browse the full function reference and vignettes on the [pkgdown site](https://lauyeehow1986-hub.github.io/dicomtk/).
