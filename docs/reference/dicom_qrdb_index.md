# Build or Query a Local DICOM Query/Retrieve Index Database (`dcmqrdb`)

Scans a directory of DICOM files and builds a tidy index table organized
by Patient, Study, Series, and Instance UIDs (`dcmqrdb` model).

## Usage

``` r
dicom_qrdb_index(directory, recursive = TRUE)
```

## Arguments

- directory:

  Path to a directory containing DICOM files.

- recursive:

  Logical. Scan subdirectories recursively. Default is `TRUE`.

## Value

A [tibble::tibble](https://tibble.tidyverse.org/reference/tibble.html)
with columns `file`, `PatientID`, `PatientName`, `StudyInstanceUID`,
`StudyDate`, `Modality`, `SeriesInstanceUID`, `SOPInstanceUID`, `Rows`,
and `Columns`.

## Examples

``` r
ext_dir <- system.file("extdata", package = "dicomtk")
dicom_qrdb_index(ext_dir)
#> # A tibble: 38 × 113
#>    file                PatientID PatientName StudyInstanceUID StudyDate Modality
#>    <chr>               <chr>     <chr>       <chr>            <chr>     <chr>   
#>  1 C:/Users/user/App… 98890234  Doe^Peter   1.3.6.1.4.1.596… 20010101  CT      
#>  2 C:/Users/user/App… FIXTURE   Fixture^Sy… NA               NA        OT      
#>  3 C:/Users/user/App… FIXTURE   قباني^لنزار NA               NA        OT      
#>  4 C:/Users/user/App… FIXTURE   Люкceмбypг  NA               NA        OT      
#>  5 C:/Users/user/App… FIXTURE   Wang^XiaoD… NA               NA        OT      
#>  6 C:/Users/user/App… FIXTURE   Äneas^Rüdi… NA               NA        OT      
#>  7 C:/Users/user/App… FIXTURE   Διονυσιος   NA               NA        OT      
#>  8 C:/Users/user/App… FIXTURE   שרון^דבורה  NA               NA        OT      
#>  9 C:/Users/user/App… FIXTURE   ﾔﾏﾀﾞ^ﾀﾛｳ=山田… NA               NA        OT      
#> 10 C:/Users/user/App… FIXTURE   Yamada^Tar… NA               NA        OT      
#> # ℹ 28 more rows
#> # ℹ 107 more variables: SeriesInstanceUID <chr>, SOPInstanceUID <chr>,
#> #   Rows <chr>, Columns <chr>, FileMetaInformationGroupLength <chr>,
#> #   FileMetaInformationVersion <chr>, MediaStorageSOPClassUID <chr>,
#> #   MediaStorageSOPInstanceUID <chr>, TransferSyntaxUID <chr>,
#> #   ImplementationClassUID <chr>, ImplementationVersionName <chr>,
#> #   SourceApplicationEntityTitle <chr>, SpecificCharacterSet <chr>, …
```
