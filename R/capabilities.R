#' Report Capabilities of This dicomtk Build
#'
#' Like [base::capabilities()], reports which optional features of `dicomtk`
#' are available in the current session: which compressed transfer syntaxes
#' can be decoded, whether DCMTK is linked in or installed, and whether the
#' suggested packages behind optional features are installed.
#'
#' The check is fast and offline: it does not contact PACS nodes or LLM
#' servers.
#'
#' @param what Optional character vector of capability names to report.
#'   Defaults to all of them.
#'
#' @return A named logical vector. Its names are:
#' \describe{
#'   \item{`dcmtk_library`}{`dicomtk` was compiled against the DCMTK C++
#'     library.}
#'   \item{`dcmtk_tools`}{DCMTK command-line tools (e.g. `dcmdjpeg`) were found
#'     via `getOption("dicomtk.dcmtk_bin")`, `DCMTK_BIN`, or the `PATH`.}
#'   \item{`rle`, `deflate`, `jpeg`, `jpeg_lossless`, `jpeg_ls`, `jpeg2000`,
#'     `htj2k`}{[dicom_decompress()] can decode that transfer syntax family.
#'     See [dicom_codecs()] for the per-transfer-syntax breakdown. `jpeg2000`
#'     and `htj2k` come from the optional OpenJPEG build dependency (HTJ2K
#'     needs OpenJPEG >= 2.5.0), not from DCMTK, whose JPEG 2000 module is a
#'     commercial add-on; see [dicom_decompress()] for how to enable them.}
#'   \item{`network`}{DIMSE networking ([dicom_echo()], [dicom_find()], ...);
#'     always native.}
#'   \item{`nifti`}{NIfTI export ([dicom_to_nifti()]); needs \pkg{RNifti}.}
#'   \item{`viewer`}{Interactive viewer ([dicom_viewer()]); needs \pkg{shiny}.}
#'   \item{`volume_render`}{3D rendering ([render_volume()]); needs \pkg{rgl}.}
#'   \item{`ocr`}{Burned-in text detection; needs \pkg{tesseract}.}
#'   \item{`crypto`}{Key-based pseudonymisation and signing (\pkg{openssl},
#'     always installed with `dicomtk`).}
#'   \item{`parallel`}{Parallel de-identification; needs \pkg{mirai}.}
#'   \item{`archive_db`}{Archive indexing; needs \pkg{DBI} and \pkg{duckdb}.}
#' }
#' @seealso [dicom_codecs()], [dicom_info()]
#' @export
#' @examples
#' dicom_capabilities()
#' dicom_capabilities(c("jpeg", "jpeg_ls"))
dicom_capabilities <- function(what = NULL) {
  cod <- dicom_codecs()
  can <- function(pattern) {
    any(cod$decodable[grepl(pattern, cod$transfer_syntax)])
  }
  has_pkg <- function(...) {
    all(vapply(c(...), requireNamespace, logical(1), quietly = TRUE))
  }
  tools <- c("dcmdjpeg", "dcmdjpls", "dcmdrle", "dcmconv")

  caps <- c(
    dcmtk_library = cpp_dcmtk_linked(),
    dcmtk_tools   = any(nzchar(vapply(tools, dcmtk_find_bin, character(1)))),
    rle           = can("^1\\.2\\.840\\.10008\\.1\\.2\\.5$"),
    deflate       = can("^1\\.2\\.840\\.10008\\.1\\.2\\.1\\.99$"),
    jpeg          = can("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.5[01]$"),
    jpeg_lossless = can("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.(57|70)$"),
    jpeg_ls       = can("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.8[01]$"),
    jpeg2000      = can("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.9[01]$"),
    htj2k         = can("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.20[123]$"),
    network       = TRUE,
    nifti         = has_pkg("RNifti"),
    viewer        = has_pkg("shiny"),
    volume_render = has_pkg("rgl"),
    ocr           = has_pkg("tesseract"),
    crypto        = has_pkg("openssl"),
    parallel      = has_pkg("mirai"),
    archive_db    = has_pkg("DBI", "duckdb")
  )

  if (is.null(what)) {
    return(caps)
  }
  what <- as.character(what)
  unknown <- setdiff(what, names(caps))
  if (length(unknown)) {
    cli::cli_abort(c(
      "Unknown capabilit{?y/ies}: {.val {unknown}}.",
      i = "Available: {.val {names(caps)}}."
    ))
  }
  caps[what]
}
