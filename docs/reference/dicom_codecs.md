# List Decodable DICOM Transfer Syntaxes

Reports, for common compressed transfer syntaxes, which decoders
available in this session can decompress them via
[`dicom_decompress()`](https://lauyeehow1986-hub.github.io/dicomtk/reference/dicom_decompress.md).

## Usage

``` r
dicom_codecs()
```

## Value

A [tibble::tibble](https://tibble.tidyverse.org/reference/tibble.html)
with columns `transfer_syntax`, `name`, `native`, `library` (DCMTK
compiled in), `cli_tool` (DCMTK binary that would be used, or `NA`), and
`decodable`.

## Examples

``` r
dicom_codecs()
#> # A tibble: 16 × 6
#>    transfer_syntax         name                native library cli_tool decodable
#>    <chr>                   <chr>               <lgl>  <lgl>   <chr>    <lgl>    
#>  1 1.2.840.10008.1.2       Implicit VR Little… TRUE   FALSE   NA       TRUE     
#>  2 1.2.840.10008.1.2.1     Explicit VR Little… TRUE   FALSE   NA       TRUE     
#>  3 1.2.840.10008.1.2.2     Explicit VR Big En… TRUE   FALSE   NA       TRUE     
#>  4 1.2.840.10008.1.2.1.99  Deflated Explicit … TRUE   FALSE   NA       TRUE     
#>  5 1.2.840.10008.1.2.5     RLE Lossless        TRUE   FALSE   NA       TRUE     
#>  6 1.2.840.10008.1.2.4.50  JPEG Baseline (Pro… FALSE  FALSE   NA       FALSE    
#>  7 1.2.840.10008.1.2.4.51  JPEG Extended (Pro… FALSE  FALSE   NA       FALSE    
#>  8 1.2.840.10008.1.2.4.57  JPEG Lossless (Pro… FALSE  FALSE   NA       FALSE    
#>  9 1.2.840.10008.1.2.4.70  JPEG Lossless SV1 … FALSE  FALSE   NA       FALSE    
#> 10 1.2.840.10008.1.2.4.80  JPEG-LS Lossless    FALSE  FALSE   NA       FALSE    
#> 11 1.2.840.10008.1.2.4.81  JPEG-LS Near-Lossl… FALSE  FALSE   NA       FALSE    
#> 12 1.2.840.10008.1.2.4.90  JPEG 2000 Lossless  TRUE   FALSE   NA       TRUE     
#> 13 1.2.840.10008.1.2.4.91  JPEG 2000           TRUE   FALSE   NA       TRUE     
#> 14 1.2.840.10008.1.2.4.201 HTJ2K Lossless      TRUE   FALSE   NA       TRUE     
#> 15 1.2.840.10008.1.2.4.202 HTJ2K Lossless RPCL TRUE   FALSE   NA       TRUE     
#> 16 1.2.840.10008.1.2.4.203 HTJ2K               TRUE   FALSE   NA       TRUE     
```
