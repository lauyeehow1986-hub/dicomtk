# Report Capabilities of This dicomtk Build

Like [`base::capabilities()`](https://rdrr.io/r/base/capabilities.html),
reports which optional features of `dicomtk` are available in the
current session: which compressed transfer syntaxes can be decoded,
whether DCMTK is linked in or installed, and whether the suggested
packages behind optional features are installed.

## Usage

``` r
dicom_capabilities(what = NULL)
```

## Arguments

- what:

  Optional character vector of capability names to report. Defaults to
  all of them.

## Value

A named logical vector. Its names are:

- `dcmtk_library`:

  `dicomtk` was compiled against the DCMTK C++ library.

- `dcmtk_tools`:

  DCMTK command-line tools (e.g. `dcmdjpeg`) were found via
  `getOption("dicomtk.dcmtk_bin")`, `DCMTK_BIN`, or the `PATH`.

- `rle`, `deflate`, `jpeg`, `jpeg_lossless`, `jpeg_ls`, `jpeg2000`,
  `htj2k`:

  [`dicom_decompress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md)
  can decode that transfer syntax family. See
  [`dicom_codecs()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md)
  for the per-transfer-syntax breakdown. `jpeg2000` and `htj2k` come
  from the optional OpenJPEG build dependency (HTJ2K needs OpenJPEG \>=
  2.5.0), not from DCMTK, whose JPEG 2000 module is a commercial add-on;
  see
  [`dicom_decompress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md)
  for how to enable them.

- `network`:

  DIMSE networking
  ([`dicom_echo()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_echo.md),
  [`dicom_find()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_find.md),
  ...); always native.

- `nifti`:

  NIfTI export
  ([`dicom_to_nifti()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_to_nifti.md));
  needs RNifti.

- `viewer`:

  Interactive viewer
  ([`dicom_viewer()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_viewer.md));
  needs shiny.

- `volume_render`:

  3D rendering
  ([`render_volume()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/render_volume.md));
  needs rgl.

- `ocr`:

  Burned-in text detection; needs tesseract.

- `crypto`:

  Key-based pseudonymisation and signing (openssl, always installed with
  `dicomtk`).

- `parallel`:

  Parallel de-identification; needs mirai.

- `archive_db`:

  Archive indexing; needs DBI and duckdb.

## Details

The check is fast and offline: it does not contact PACS nodes or LLM
servers.

## See also

[`dicom_codecs()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_codecs.md),
[`dicom_info()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_info.md)

## Examples

``` r
dicom_capabilities()
#> dcmtk_library   dcmtk_tools           rle       deflate          jpeg 
#>         FALSE         FALSE          TRUE          TRUE         FALSE 
#> jpeg_lossless       jpeg_ls      jpeg2000         htj2k       network 
#>         FALSE         FALSE          TRUE          TRUE          TRUE 
#>         nifti        viewer volume_render           ocr        crypto 
#>          TRUE          TRUE          TRUE          TRUE          TRUE 
#>      parallel    archive_db 
#>          TRUE          TRUE 
dicom_capabilities(c("jpeg", "jpeg_ls"))
#>    jpeg jpeg_ls 
#>   FALSE   FALSE 
```
