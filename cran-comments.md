## Resubmission / Package Update

This updates `dicomtk` from CRAN version `0.1.0` to `0.6.0`.

Summary of notable updates since `0.1.0`:
* Added DICOM volume geometry, modality transforms, NIfTI/PNG conversion, DICOM SEG / RTSTRUCT / TID 1500 SR support, PS3.15 deidentification with Argon2id/AES-GCM custody and pixel/defacing helpers, WSI pyramid reading/synthesis, DuckDB indexing, DICOMweb/FHIR/OMOP MI-CDM interoperability, and synthetic phantom generation.
* Restored `graphics::par()` inside `dicom_to_png()` strictly before `grDevices::dev.off()` (`after = FALSE`) so no stray graphics device (`Rplots.pdf`) is ever created.
* Replaced `library(dicomtk)` inside the `mirai` worker with `loadNamespace("dicomtk")`.
* Fixed `RNifti` (>= 1.9.0) single-slice 2D `pixdim` handling in `R/nifti.R` (`nifti_write_rnifti()`) and widened the `snprintf` buffer in `src/rcpp_deid.cpp` (`shift_da()`) to clear GCC 15 `-Wformat-truncation` warnings.
* Quoted `'R'`, `'C++'`, and expanded `'PACS'`, `'API'`, and `'AI'` in `DESCRIPTION`.

## Notes for CRAN reviewers

* `configure` and `cleanup` carry mode `100755` in git; on Windows builds `R CMD build` automatically restores execute permissions.
* No external system installation is required: the bundled `'C++17'` / `Rcpp` engine compiles from source (tarball size < 5 MB).
* The `R CMD check --as-cran` check passes with zero errors and zero warnings across all examples (`--run-donttest`), tests, and all 8 vignettes.

## Test environments

* Local Windows 11 x64, R 4.5.2 (ucrt), Rtools45 (GCC 14.3.0, C++17)
* GitHub Actions (`R-CMD-check`, `0 errors | 0 warnings | 0 notes` on all four):
  * `macos-latest` (R release, arm64)
  * `windows-latest` (R release)
  * `ubuntu-latest` (R release)
  * `ubuntu-latest` (R devel)

## Reverse dependencies

There are no reverse dependencies on CRAN (`dicomtk` `0.1.0` is the current CRAN release; companion satellite packages `dicomtk.ai`, `dicomtk.server`, and `dicomtk.fl` will be submitted in subsequent waves once `0.6.0` is published).
