## Resubmission / Package Update

This updates `dicomtk` from CRAN version `0.1.0` to `0.7.0`.

Summary of notable updates since `0.1.0`:
* Added DICOM volume geometry, modality transforms, NIfTI/PNG conversion, DICOM SEG / RTSTRUCT / TID 1500 SR support, PS3.15 deidentification with Argon2id/AES-GCM custody and pixel/defacing helpers, WSI pyramid reading/synthesis, DuckDB indexing, DICOMweb/FHIR/OMOP MI-CDM interoperability, and synthetic phantom generation.
* Added JPEG / JPEG-LS decompression through an optional DCMTK installation, `dicom_capabilities()`, and lifecycle deprecations for arguments of the original `dcmtk` package.
* Added JPEG 2000 / HTJ2K decoding and JPEG 2000 encoding through OpenJPEG, an optional system library.
* Fixed reading of Deflated, Big Endian and preamble-less files, character sets, bit depths and colour images, and corrected several de-identification defects.
* Moved `openssl` from Suggests to Imports, because the default de-identification path needs it.
* Restored `graphics::par()` inside `dicom_to_png()` strictly before `grDevices::dev.off()` (`after = FALSE`) so no stray graphics device (`Rplots.pdf`) is ever created.
* Replaced `library(dicomtk)` inside the `mirai` worker with `loadNamespace("dicomtk")`.
* Fixed `RNifti` (>= 1.9.0) single-slice 2D `pixdim` handling in `R/nifti.R` (`nifti_write_rnifti()`) and widened the `snprintf` buffer in `src/rcpp_deid.cpp` (`shift_da()`) to clear GCC 15 `-Wformat-truncation` warnings.
* Quoted `'R'`, `'C++'`, and expanded `'PACS'`, `'API'`, and `'AI'` in `DESCRIPTION`.

## Notes for CRAN reviewers

* `configure` and `cleanup` carry mode `100755` in git; on Windows builds `R CMD build` automatically restores execute permissions.
* No external system installation is required: the bundled `'C++17'` / `Rcpp` engine compiles from source (tarball size < 5 MB). `configure` and `configure.win` use OpenJPEG when it is already installed and build without it otherwise; nothing is downloaded. The check gives the same result with and without it.
* `R CMD check --as-cran --run-donttest` gives 0 errors, 0 warnings and 2 notes on the local Windows machine. Both notes come from that machine, not the package:
  * "unable to verify current time": the time server could not be reached.
  * A directory named `'NULL'` in the check directory: created at R startup by the `rig` R installation manager, which creates the directory named in `R_LIBS_USER`. An empty package gives the same note.
* The check also passes with only the hard dependencies available (`_R_CHECK_DEPENDS_ONLY_=true`): 0 errors, 0 warnings, 0 notes.

## Test environments

* Local Windows 11 x64, R 4.5.2 (ucrt), Rtools45 (GCC 14.3.0, C++17)
* GitHub Actions (`R-CMD-check`, `0 errors | 0 warnings | 0 notes` on all four):
  * `macos-15-intel` (R release, x86_64)
  * `windows-latest` (R release)
  * `ubuntu-latest` (R release)
  * `ubuntu-latest` (R devel)

## Reverse dependencies

There are no reverse dependencies on CRAN (`dicomtk` `0.1.0` is the current CRAN release; companion satellite packages `dicomtk.ai`, `dicomtk.server`, and `dicomtk.fl` will be submitted in subsequent waves once `0.7.0` is published).
