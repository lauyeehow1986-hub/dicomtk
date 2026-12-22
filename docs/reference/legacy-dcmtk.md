# Legacy Compatibility Functions from `dcmtk`

Backward-compatible wrappers for functions in the original `dcmtk` R
package (`dcmdump`, `dcmdump_full`, `dcmhd`, `wide_hdr`, `burned_annot`,
`dcmodify`, `dcm_anon`, `dcm_subtract_date`, `dcmj2pnm`, `dcmdjpeg`,
`dcmdrle`, `dcmcrle`, `check_dcmtk_cmd`), now powered by the native
`dicomtk` C++17 engine without requiring external CLI binaries.

## Usage

``` r
dcmdump(
  file,
  opts = lifecycle::deprecated(),
  frontopts = lifecycle::deprecated(),
  verbose = lifecycle::deprecated(),
  ...
)

dcmdump_full(
  file,
  opts = lifecycle::deprecated(),
  frontopts = lifecycle::deprecated(),
  verbose = lifecycle::deprecated(),
  ...
)

dcmhd(file, ...)

wide_hdr(hdr, keep_tags = lifecycle::deprecated(), ...)

burned_annot(file, ...)

dcmodify(
  file,
  tags = list(),
  outfile = file,
  opts = lifecycle::deprecated(),
  frontopts = lifecycle::deprecated(),
  verbose = lifecycle::deprecated(),
  ...
)

dcm_anon(
  file,
  outfile = NULL,
  rem_tags = lifecycle::deprecated(),
  mod_tags = lifecycle::deprecated(),
  insert_tags = lifecycle::deprecated(),
  new_uids = lifecycle::deprecated(),
  new_date = lifecycle::deprecated(),
  new_time = lifecycle::deprecated(),
  verbose_flag = lifecycle::deprecated(),
  ...
)

dcm_subtract_date(
  file,
  outfile = NULL,
  shift_days = -365L,
  base_date = lifecycle::deprecated(),
  origin = lifecycle::deprecated(),
  date_tags = lifecycle::deprecated(),
  ...
)

dcmj2pnm(
  file,
  outfile = tempfile(fileext = ".png"),
  opts = lifecycle::deprecated(),
  ...
)

dcmdjpeg(
  file,
  outfile = NULL,
  opts = lifecycle::deprecated(),
  frontopts = lifecycle::deprecated(),
  verbose = lifecycle::deprecated(),
  ...
)

dcmdrle(file, outfile = NULL, opts = lifecycle::deprecated(), ...)

dcmcrle(file, outfile = NULL, opts = lifecycle::deprecated(), ...)

check_dcmtk_cmd(cmd = "dcmdump")
```

## Arguments

- file:

  Path to DICOM file(s).

- opts, frontopts:

  **\[deprecated\]** DCMTK command-line flag strings. Non-empty values
  are an error.

- verbose:

  **\[deprecated\]** Ignored.

- ...:

  Additional arguments passed to modern `dicomtk` equivalents.

- hdr:

  A header data frame or tibble returned by
  [`read_dicom_header()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/read_dicom_header.md),
  or DICOM file path(s).

- keep_tags:

  **\[deprecated\]** Tags to keep. Filter the long header (e.g. with
  [`dplyr::filter()`](https://dplyr.tidyverse.org/reference/filter.html))
  before calling `wide_hdr()`.

- tags:

  Named list of tags and values to modify.

- outfile:

  Output file path. `NULL` writes to a temporary file.

- rem_tags:

  **\[deprecated\]** Tags to remove; use `extra_remove_tags` (see
  [`dicom_anonymize()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_anonymize.md)).

- mod_tags, insert_tags:

  **\[deprecated\]** Named `c(tag = value)` to modify / insert; use
  `replace_tags`.

- new_uids:

  **\[deprecated\]** Use `regenerate_uids`.

- new_date, new_time:

  **\[deprecated\]** Value written to every `DA` / `TM` element; use
  `replace_tags`.

- verbose_flag:

  **\[deprecated\]** Ignored.

- shift_days:

  Integer number of days to shift dates (default `-365L`).

- base_date, origin:

  **\[deprecated\]** Dates were mapped as `date - base_date + origin`;
  now `shift_days = origin - base_date`. `origin` defaults to
  `1900-01-01`, as in `dcmtk`.

- date_tags:

  **\[deprecated\]** Not supported: every `DA` element is shifted.
  Supplying it is an error.

- cmd:

  Command name.

## Value

Return values depend on the specific legacy wrapper function called:

- `dcmdump`:

  Character vector formatted similarly to CLI `dcmdump` output with tag,
  VR, value, length, VM, and keyword.

- `dcmdump_full`:

  A [tibble::tibble](https://tibble.tidyverse.org/reference/tibble.html)
  containing full header and nested sequence items as returned by
  [`read_dicom()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/read_dicom.md).

- `dcmhd`:

  A [tibble::tibble](https://tibble.tidyverse.org/reference/tibble.html)
  containing the top-level DICOM header elements.

- `wide_hdr`:

  A wide
  [tibble::tibble](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per file and columns corresponding to DICOM element
  keywords.

- `burned_annot`:

  Character scalar value of the `BurnedInAnnotation (0028,0301)` tag.

- `dcmodify`:

  Character vector of modified DICOM file paths as returned by
  [`dicom_modify()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_modify.md).

- `dcm_anon`, `dcm_subtract_date`:

  Character vector of anonymized DICOM file paths as returned by
  [`dicom_anonymize()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_anonymize.md).

- `dcmj2pnm`:

  Character path to the rendered output PNG file as returned by
  [`dicom_to_png()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_to_png.md).

- `dcmdjpeg`, `dcmdrle`:

  Character path to the decompressed DICOM file as returned by
  [`dicom_decompress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md).

- `dcmcrle`:

  Character path to the compressed DICOM file as returned by
  [`dicom_compress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_compress.md).

- `check_dcmtk_cmd`:

  Logical `TRUE` indicating the native DCMTK engine is available.

## Migrating from `dcmtk`

Arguments of the original `dcmtk` functions are still accepted but are
**\[deprecated\]** and emit a
[`lifecycle::deprecate_warn()`](https://lifecycle.r-lib.org/reference/deprecate_soft.html)
warning:

- **Translatable arguments** are converted to the format `dicomtk`
  requires and passed to the modern equivalent. Tags become upper-case
  `"(GGGG,EEEE)"` (exact keywords such as `"PatientName"` are resolved),
  dates become `"YYYYMMDD"` and times `"HHMMSS"`. For example,
  `dcm_anon(rem_tags = )` becomes
  `dicom_anonymize(extra_remove_tags = )`, and
  `dcm_subtract_date(base_date, origin)` becomes
  `shift_days = origin - base_date`.

- **DCMTK command-line flag strings** (`opts`, `frontopts`, `add_opts`)
  have no equivalent because `dicomtk` does not pass flags to DCMTK
  programs. A non-empty value is an error
  ([`lifecycle::deprecate_stop()`](https://lifecycle.r-lib.org/reference/deprecate_soft.html));
  an empty string, or the old no-op default, only warns.

- The old positional order `fn(file, opts, outfile)` of `dcmcrle()`,
  `dcmdrle()`,
  [`dcm2xml()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dcm2xml.md)
  and
  [`dcm2pdf()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dcm2pdf.md)
  is detected and handled.
