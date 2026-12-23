.onLoad <- function(libname, pkgname) {
  cpp_dcmtk_init()
}

.onUnload <- function(libpath) {
  cpp_dcmtk_cleanup()
  library.dynam.unload("dicomtk", libpath)
}

#' Check DCMTK Backend Availability and Version
#'
#' Returns `TRUE` if the bundled DCMTK C++ engine and data dictionary are
#' initialized and ready.
#'
#' @return A logical scalar (`TRUE`).
#' @export
#' @examples
#' have_dcmtk()
have_dcmtk <- function() {
  info <- cpp_dcmtk_version()
  isTRUE(info$codecs_registered)
}

#' Inspect Bundled DCMTK Configuration and Version Info
#'
#' Returns a tidy tibble describing the bundled DCMTK version, data dictionary
#' edition, number of standard tags, the active C++ backend, and the version of
#' the optional OpenJPEG library used for JPEG 2000 / HTJ2K decoding (`NA` when
#' `dicomtk` was built without it).
#'
#' @return A [tibble::tibble] with DCMTK configuration details.
#' @seealso [dicom_capabilities()], [dicom_codecs()]
#' @export
#' @examples
#' dicom_info()
dicom_info <- function() {
  info <- cpp_dcmtk_version()
  opj <- cpp_openjpeg_version()
  tibble::tibble(
    dcmtk_version = info$dcmtk_version,
    dictionary_standard = info$dictionary_standard,
    dictionary_entries = info$dictionary_entries,
    backend = info$backend,
    codecs_registered = info$codecs_registered,
    openjpeg_version = if (nzchar(opj)) opj else NA_character_,
    htj2k = cpp_has_htj2k()
  )
}

if (getRversion() >= "2.15.1") {
  utils::globalVariables(c(
    "in_p", "out_p", "p_spec", "u_k", "p_k", "d_k",
    "drop_wsi", "is_d", "d_dir", "worker_fn"
  ))
}
