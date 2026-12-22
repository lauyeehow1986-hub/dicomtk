# Turning optional-codec skips into failures.
#
# Most codec tests skip when the decoder is missing, which is right for CRAN
# and for a plain source install. It is wrong for a CI job whose whole purpose
# is to install OpenJPEG (or DCMTK) and prove the codec works: there a skip
# looks green while testing nothing.
#
# Set DICOMTK_REQUIRE_CODECS to a comma-separated list of capability names
# from dicom_capabilities(), or to "all", and any listed capability that is
# FALSE becomes a test failure instead:
#
#   DICOMTK_REQUIRE_CODECS=jpeg2000,htj2k Rscript -e 'testthat::test_local()'

dicomtk_required_codecs <- function() {
  raw <- trimws(Sys.getenv("DICOMTK_REQUIRE_CODECS", unset = ""))
  if (!nzchar(raw)) {
    return(character())
  }
  parts <- trimws(strsplit(raw, "[,[:space:]]+")[[1]])
  parts[nzchar(parts)]
}

# Fails the calling test when `codec` was demanded via DICOMTK_REQUIRE_CODECS
# but this build cannot provide it. A no-op otherwise, so the caller's own
# skip_if_not() still governs the ordinary case.
require_codec <- function(codec) {
  wanted <- dicomtk_required_codecs()
  if (!length(wanted)) {
    return(invisible(FALSE))
  }
  if (!("all" %in% wanted) && !(codec %in% wanted)) {
    return(invisible(FALSE))
  }
  caps <- dicom_capabilities()
  if (!(codec %in% names(caps))) {
    testthat::fail(sprintf(
      "DICOMTK_REQUIRE_CODECS names '%s', which is not a dicomtk capability.",
      codec
    ))
    return(invisible(FALSE))
  }
  if (!isTRUE(unname(caps[codec]))) {
    testthat::fail(sprintf(
      paste0(
        "DICOMTK_REQUIRE_CODECS demands '%s' but this build cannot decode it. ",
        "OpenJPEG: %s; HTJ2K: %s; DCMTK linked: %s."
      ),
      codec,
      if (nzchar(dicomtk:::cpp_openjpeg_version())) {
        dicomtk:::cpp_openjpeg_version()
      } else {
        "absent"
      },
      dicomtk:::cpp_has_htj2k(),
      dicomtk:::cpp_dcmtk_linked()
    ))
  }
  invisible(TRUE)
}

# skip(), unless DICOMTK_REQUIRE_CODECS says this codec must work here.
skip_codec_unless_required <- function(codec, message) {
  require_codec(codec)
  testthat::skip(message)
}

# Maps a transfer syntax UID onto the dicom_capabilities() name covering it.
dicomtk_codec_for_ts <- function(ts) {
  if (grepl("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.9[01]$", ts)) {
    "jpeg2000"
  } else if (grepl("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.20[123]$", ts)) {
    "htj2k"
  } else if (grepl("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.8[01]$", ts)) {
    "jpeg_ls"
  } else if (grepl("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.(57|70)$", ts)) {
    "jpeg_lossless"
  } else if (grepl("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.5[01]$", ts)) {
    "jpeg"
  } else if (ts == "1.2.840.10008.1.2.5") {
    "rle"
  } else if (ts == "1.2.840.10008.1.2.1.99") {
    "deflate"
  } else {
    NA_character_
  }
}
