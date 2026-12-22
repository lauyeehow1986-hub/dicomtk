# Extract Encapsulated PDF from a DICOM File

Extracts the binary PDF document stored in tag
`(0042,0011) EncapsulatedDocument`.

## Usage

``` r
dcm2pdf(
  file,
  out_path = tempfile(fileext = ".pdf"),
  opts = lifecycle::deprecated(),
  outfile = lifecycle::deprecated(),
  ...
)
```

## Arguments

- file:

  Path to an Encapsulated PDF DICOM file.

- out_path:

  Output `.pdf` path. Defaults to a temporary `.pdf` file.

- opts:

  **\[deprecated\]** DCMTK `dcm2pdf` command-line flags. A non-empty
  value is an error; `dicomtk` does not pass flags to DCMTK programs.

- outfile:

  **\[deprecated\]** Use `out_path`.

- ...:

  Additional unused arguments.

## Value

Character string of the output `.pdf` file path.
