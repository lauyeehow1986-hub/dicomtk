# dicomtk: Comprehensive ‘DICOM’ Toolkit for Medical Imaging in R

`dicomtk` (`0.7.0`) is the core R package of the four-package
**dicomtk** imaging ecosystem (`dicomtk`,
[`dicomtk.ai`](https://lauyeehow1986-hub.github.io/dicomtk.ai/),
[`dicomtk.server`](https://lauyeehow1986-hub.github.io/dicomtk.server/),
[`dicomtk.fl`](https://lauyeehow1986-hub.github.io/dicomtk.fl/)). It is
synchronized with **OFFIS DCMTK 3.7.1 (PS 3.6-2026d)** and powered by a
**bundled C++17 / Rcpp engine** requiring zero external installation.

------------------------------------------------------------------------

## Installation

Install pre-compiled binaries or source directly from
[R-Universe](https://lauyeehow1986-hub.r-universe.dev):

[`install.packages`](https://rdrr.io/r/utils/install.packages.html)`(`` `` ``"dicomtk"``,`` `` repos ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(`` `` ``"https://lauyeehow1986-hub.r-universe.dev"``,`` `` ``"https://cloud.r-project.org"`` `` ``)`` ``)`

Or install from GitHub:

`remotes``::`[`install_github`](https://remotes.r-lib.org/reference/install_github.html)`(``"lauyeehow1986-hub/dicomtk"``)`

### Optional: JPEG 2000 and HTJ2K support

`dicomtk` decodes uncompressed, Deflated and RLE Lossless pixel data out
of the box, and JPEG / JPEG-LS through DCMTK. **JPEG 2000 and HTJ2K need
one extra system library**, because DCMTK’s own JPEG 2000 module
(`dcmjp2k`) is a commercial OFFIS product and is not part of the
open-source toolkit. `dicomtk` uses [OpenJPEG](https://www.openjpeg.org)
(BSD-2-Clause) instead.

| Transfer syntax | UID | Needs |
|----|----|----|
| JPEG 2000 Lossless / JPEG 2000 | `1.2.840.10008.1.2.4.90` / `.91` | OpenJPEG |
| HTJ2K Lossless / RPCL / HTJ2K | `1.2.840.10008.1.2.4.201` / `.202` / `.203` | OpenJPEG **\>= 2.5.0** |

Install OpenJPEG first:

``` sh
brew install openjpeg                       # macOS
sudo apt install libopenjp2-7-dev           # Debian / Ubuntu
sudo dnf install openjpeg2-devel            # Fedora / RHEL
pacman -S mingw-w64-ucrt-x86_64-openjpeg2   # Windows, in the Rtools shell
```

then **reinstall `dicomtk` from source** so its `configure` script picks
the library up (a pre-built binary will not have it compiled in):

[`install.packages`](https://rdrr.io/r/utils/install.packages.html)`(``"dicomtk"``, type ``=`` ``"source"``)`` ``# or: remotes::install_github("lauyeehow1986-hub/dicomtk")`

`configure` finds OpenJPEG with `pkg-config`, and failing that by
searching the usual install prefixes. To point it somewhere specific, or
to opt out:

``` sh
OPENJPEG_CFLAGS="-I/opt/openjpeg/include/openjpeg-2.5" \
OPENJPEG_LIBS="-L/opt/openjpeg/lib -lopenjp2" R CMD INSTALL .

DICOMTK_DISABLE_OPENJPEG=1 R CMD INSTALL .   # build without it
```

#### Checking that it worked

[`dicom_capabilities()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_capabilities.md)
reports what this build can do, and
[`dicom_codecs()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md)
breaks it down per transfer syntax:

[`library`](https://rdrr.io/r/base/library.html)`(`[`dicomtk`](https://github.com/lauyeehow1986-hub/dicomtk)`)`` `` `[`dicom_capabilities`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_capabilities.md)`(`[`c`](https://rdrr.io/r/base/c.html)`(``"jpeg2000"``, ``"htj2k"``)``)`` ``#> jpeg2000 htj2k`` ``#> TRUE TRUE`` `` `[`dicom_info`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_info.md)`(``)``[``, `[`c`](https://rdrr.io/r/base/c.html)`(``"openjpeg_version"``, ``"htj2k"``)``]`` ``#> # A tibble: 1 x 2`` ``#> openjpeg_version htj2k`` ``#> <chr> <lgl>`` ``#> 1 2.5.4 TRUE`` `` `[`subset`](https://rdrr.io/r/base/subset.html)`(`[`dicom_codecs`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md)`(``)``, `[`grepl`](https://rdrr.io/r/base/grep.html)`(``"4\\.(90|91|20)"``, ``transfer_syntax``)``,`` `` `[`c`](https://rdrr.io/r/base/c.html)`(``transfer_syntax``, ``name``, ``decodable``)``)`

If `jpeg2000` is `FALSE`, OpenJPEG was not found at build time. If
`htj2k` alone is `FALSE`, OpenJPEG is older than 2.5.0. In both cases
[`dicom_decompress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md)
says so and tells you what to install.

Both are also covered by the test suite, which skips these transfer
syntaxes when no decoder is present. To make a missing codec a
**failure** instead of a skip — useful in CI, where a silent skip looks
green — set:

``` sh
DICOMTK_REQUIRE_CODECS=jpeg2000,htj2k Rscript -e 'testthat::test_local()'
```

------------------------------------------------------------------------

## How to Use `dicomtk`

### 1. Read Headers, 3D Volumes & Coordinate Transforms

[`library`](https://rdrr.io/r/base/library.html)`(`[`dicomtk`](https://github.com/lauyeehow1986-hub/dicomtk)`)`` `[`library`](https://rdrr.io/r/base/library.html)`(`[`dplyr`](https://dplyr.tidyverse.org)`)`` `` ``dcm_file`` ``<-`` `[`system.file`](https://rdrr.io/r/base/system.file.html)`(``"extdata"``, ``"example.dcm"``, package ``=`` ``"dicomtk"``)`` `` ``# Read DICOM metadata as a tidy tibble`` `[`read_dicom`](https://lauyeehow1986-hub.github.io/dicomtk/reference/read_dicom.md)`(``dcm_file``)`` ``|>`` `` `[`filter`](https://dplyr.tidyverse.org/reference/filter.html)`(``group`` ``==`` ``"0028"``)`` ``|>`` `` `[`select`](https://dplyr.tidyverse.org/reference/select.html)`(``tag``, ``vr``, ``keyword``, ``value``)`` `` ``# Synthesize a 3D multi-slice phantom & reconstruct a 3D dicom_volume (LPS/RAS)`` ``tmp_dir`` ``<-`` `[`tempfile`](https://rdrr.io/r/base/tempfile.html)`(``"phantom_"``)`` `[`dicom_synthesize`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_synthesize.md)`(``"CT"``, slices ``=`` ``16``, out_dir ``=`` ``tmp_dir``)`` ``vol`` ``<-`` `[`read_dicom_volume`](https://lauyeehow1986-hub.github.io/dicomtk/reference/read_dicom_volume.md)`(``tmp_dir``)`` ``ras_vol`` ``<-`` `[`to_ras`](https://lauyeehow1986-hub.github.io/dicomtk/reference/to_ras.md)`(``vol``)`` `[`voxel_to_world`](https://lauyeehow1986-hub.github.io/dicomtk/reference/voxel_to_world.md)`(``vol``, `[`c`](https://rdrr.io/r/base/c.html)`(``1``, ``1``, ``1``)``)`

### 2. Regulatory-Grade De-Identification (PS 3.15, Pixel Cleaning & Defacing)

`kp`` ``<-`` `[`dicom_key_provider`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_key_provider.md)`(``"my-consortium-hmac-key"``)`` ``out_deid`` ``<-`` `[`tempfile`](https://rdrr.io/r/base/tempfile.html)`(``"deid_"``)`` `` ``# Jurisdiction-aware de-identification (HIPAA, GDPR, PDPA, or custom profile)`` ``res`` ``<-`` `[`dicom_deid`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_deid.md)`(`` `` ``tmp_dir``,`` `` out_dir ``=`` ``out_deid``,`` `` jurisdiction ``=`` ``"HIPAA"``,`` `` key ``=`` ``kp``,`` `` verify ``=`` ``TRUE`` ``)`` `` ``# Check residual re-identification risk & verify cryptographic attestation`` `[`dicom_deid_risk`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_deid_risk.md)`(``out_deid``)`` `[`dicom_verify_attestation`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_verify_attestation.md)`(``res``$``attestation``)`

### 3. Segmentation (`DICOM-SEG`), Radiotherapy (`RTSTRUCT`/`RTDOSE`/`DVH`) & `TID 1500` SR

`# Convert 3D mask to dicom_seg and RTSTRUCT`` ``mask`` ``<-`` `[`array`](https://rdrr.io/r/base/array.html)`(``0L``, dim ``=`` `[`dim`](https://rdrr.io/r/base/dim.html)`(``vol``$``voxels``)``)`` ``mask``[``20``:``40``, ``20``:``40``, ``4``:``12``]`` ``<-`` ``1L`` ``seg`` ``<-`` `[`dicom_seg`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_seg.md)`(``mask``, reference ``=`` ``vol``, labels ``=`` ``"Lesion"``)`` ``rt`` ``<-`` `[`seg_to_rtstruct`](https://lauyeehow1986-hub.github.io/dicomtk/reference/seg_to_rtstruct.md)`(``seg``, reference ``=`` ``vol``)`` `` ``# Compute Dose-Volume Histogram (DVH) and TID 1500 Measurement Report`` ``# dvh <- dicom_dvh(rtdose, seg)`` ``# sr <- dicom_sr_tid1500(seg, reference = vol)`

### 4. Deep Learning Dataset Export (`nnU-Net`, `MONAI`, `RO-Crate`) & QC

`# Resample to isotropic spacing and check automated image QC`` ``iso_vol`` ``<-`` `[`volume_resample`](https://lauyeehow1986-hub.github.io/dicomtk/reference/volume_resample.md)`(``vol``, spacing ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``1.5``, ``1.5``, ``1.5``)``)`` ``qc`` ``<-`` `[`dicom_image_qc`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_image_qc.md)`(``iso_vol``)`` `` ``# Export patient-level train/val splits for nnU-Net v2 or MONAI`` ``# export_nnunet(...) / export_monai(...)`

### 5. Interoperability: DICOMweb, HL7 FHIR, DuckDB Index & OMOP `MI-CDM`

`# Build a normalized DuckDB archive index & export OMOP MI-CDM tables`` ``idx`` ``<-`` `[`dicom_index_build`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_index_build.md)`(``out_deid``)`` ``occ`` ``<-`` `[`to_omop_image_occurrence`](https://lauyeehow1986-hub.github.io/dicomtk/reference/to_omop_image_occurrence.md)`(``idx``)`

### 6. Whole-Slide Imaging (WSI) Pyramids & Supplement 222 Annotations

`# Synthesize or read a multi-resolution WSI pyramid & stitch a region`` ``wsi_dir`` ``<-`` `[`tempfile`](https://rdrr.io/r/base/tempfile.html)`(``"wsi_"``)`` `[`dicom_synthesize_wsi`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_synthesize_wsi.md)`(``out_dir ``=`` ``wsi_dir``)`` ``pyr`` ``<-`` `[`read_dicom_wsi_pyramid`](https://lauyeehow1986-hub.github.io/dicomtk/reference/read_dicom_wsi_pyramid.md)`(``wsi_dir``)`` ``region`` ``<-`` `[`wsi_stitch_region`](https://lauyeehow1986-hub.github.io/dicomtk/reference/wsi_stitch_region.md)`(``pyr``, level ``=`` ``1L``, x ``=`` ``1L``, y ``=`` ``1L``, width ``=`` ``64L``, height ``=`` ``64L``)`

### 7. Compressed Pixel Data (RLE, JPEG, JPEG 2000, HTJ2K)

`# What can this build decode?`` `[`dicom_capabilities`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_capabilities.md)`(`[`c`](https://rdrr.io/r/base/c.html)`(``"rle"``, ``"jpeg"``, ``"jpeg_ls"``, ``"jpeg2000"``, ``"htj2k"``)``)`` `[`dicom_codecs`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md)`(``)`` `` ``# Decompress any supported transfer syntax to Explicit VR Little Endian`` ``plain`` ``<-`` `[`dicom_decompress`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md)`(``compressed_file``)`` `` ``# Compress: RLE Lossless, JPEG 2000 lossless, or JPEG 2000 lossy`` ``rle`` ``<-`` `[`dicom_compress`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_compress.md)`(``dcm_file``, method ``=`` ``"rle"``)`` ``j2k`` ``<-`` `[`dicom_compress`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_compress.md)`(``dcm_file``, method ``=`` ``"j2k"``)`` ``# 1.2.840.10008.1.2.4.90`` ``lossy`` ``<-`` `[`dicom_compress`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_compress.md)`(``dcm_file``, method ``=`` ``"j2k_lossy"``, ratio ``=`` ``10``)`` ``# ...4.91`` `` ``# Lossless round-trips are bit-exact`` `[`identical`](https://rdrr.io/r/base/identical.html)`(`` `` `[`as.numeric`](https://rdrr.io/r/base/numeric.html)`(`[`read_dicom_pixels`](https://lauyeehow1986-hub.github.io/dicomtk/reference/read_dicom_pixels.md)`(`[`dicom_decompress`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md)`(``j2k``)``, rescale ``=`` ``FALSE``)``)``,`` `` `[`as.numeric`](https://rdrr.io/r/base/numeric.html)`(`[`read_dicom_pixels`](https://lauyeehow1986-hub.github.io/dicomtk/reference/read_dicom_pixels.md)`(``dcm_file``, rescale ``=`` ``FALSE``)``)`` ``)`

JPEG 2000 compression needs OpenJPEG (see
[Installation](#optional-jpeg-2000-and-htj2k-support)). HTJ2K is
**decode only** — OpenJPEG has no HTJ2K encoder.

### 8. Documentation & Vignettes

Browse the full function reference and vignettes on the [pkgdown
site](https://lauyeehow1986-hub.github.io/dicomtk/).
