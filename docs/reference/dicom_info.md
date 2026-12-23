# Inspect Bundled DCMTK Configuration and Version Info

Returns a tidy tibble describing the bundled DCMTK version, data
dictionary edition, number of standard tags, the active C++ backend, and
the version of the optional OpenJPEG library used for JPEG 2000 / HTJ2K
decoding (`NA` when `dicomtk` was built without it).

## Usage

``` r
dicom_info()
```

## Value

A [tibble::tibble](https://tibble.tidyverse.org/reference/tibble.html)
with DCMTK configuration details.

## See also

[`dicom_capabilities()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_capabilities.md),
[`dicom_codecs()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md)

## Examples

``` r
dicom_info()
#> # A tibble: 1 × 7
#>   dcmtk_version dictionary_standard dictionary_entries backend codecs_registered
#>   <chr>         <chr>                            <int> <chr>   <lgl>            
#> 1 3.7.1         PS 3.6-2026d / PS …               5277 Bundle… TRUE             
#> # ℹ 2 more variables: openjpeg_version <chr>, htj2k <lgl>
```
