#' Compress a DICOM File (RLE or JPEG 2000)
#'
#' Compresses native uncompressed pixel data into an encapsulated DICOM
#' transfer syntax.
#'
#' Available methods:
#'
#' * `"rle"` (default): RLE Lossless (`1.2.840.10008.1.2.5`, DICOM PS3.5
#'   Annex G). Always available.
#' * `"j2k"`: JPEG 2000 Image Compression (Lossless Only),
#'   `1.2.840.10008.1.2.4.90`, using the reversible 5/3 wavelet.
#' * `"j2k_lossy"`: JPEG 2000 Image Compression, `1.2.840.10008.1.2.4.91`,
#'   using the irreversible 9/7 wavelet at the compression ratio given by
#'   `ratio`.
#'
#' Both JPEG 2000 methods need `dicomtk` to have been compiled against
#' OpenJPEG; check with `dicom_capabilities("jpeg2000")` and see
#' [dicom_decompress()] for how to install it. There is no HTJ2K method:
#' OpenJPEG decodes HTJ2K but cannot encode it.
#'
#' For three-sample `RGB` images the JPEG 2000 methods apply the
#' multi-component transform, so the output's Photometric Interpretation
#' becomes `YBR_RCT` (lossless) or `YBR_ICT` (lossy), as DICOM PS3.5 A.4.4
#' requires. [dicom_decompress()] converts it back to `RGB`. Lossy output also
#' sets Lossy Image Compression (0028,2110), its ratio (0028,2112) and method
#' (0028,2114), and is a new image: it gets its own SOP Instance UID and an
#' Image Type of `DERIVED`.
#'
#' @param path Input DICOM file path. Must hold uncompressed pixel data;
#'   decompress an already-encapsulated file first.
#' @param out_path Output compressed DICOM file path. Defaults to a temporary
#'   `.dcm` file.
#' @param method Compression method: `"rle"` (default), `"j2k"` or
#'   `"j2k_lossy"`.
#' @param ratio Target compression ratio for `method = "j2k_lossy"`; a number
#'   greater than 1, where 10 means roughly a tenth of the original size.
#'   Ignored by the lossless methods.
#'
#' @return Invisibly returns `out_path`.
#' @seealso [dicom_decompress()], [dicom_codecs()], [dicom_capabilities()]
#' @export
#' @examples
#' dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")
#' rle_file <- dicom_compress(dcm_file)
#' file.exists(rle_file)
#' unlink(rle_file)
#'
#' # JPEG 2000, when this build has OpenJPEG:
#' if (dicom_capabilities("jpeg2000")) {
#'   j2k_file <- dicom_compress(dcm_file, method = "j2k")
#'   back <- dicom_decompress(j2k_file)
#'   identical(
#'     as.numeric(read_dicom_pixels(back, rescale = FALSE)),
#'     as.numeric(read_dicom_pixels(dcm_file, rescale = FALSE))
#'   )
#'   unlink(c(j2k_file, back))
#' }
dicom_compress <- function(path,
                           out_path = tempfile(fileext = ".dcm"),
                           method = c("rle", "j2k", "j2k_lossy"),
                           ratio = 10) {
  method <- match.arg(method)
  if (length(path) != 1L || !file.exists(path)) {
    rlang::abort("`path` must be a single existing DICOM file path.")
  }
  path <- normalizePath(path, mustWork = TRUE)

  if (method == "rle") {
    cpp_dcm_transcode_rle(path, out_path, compress = TRUE)
    return(invisible(out_path))
  }

  if (!cpp_has_openjpeg()) {
    rlang::abort(c(
      sprintf("JPEG 2000 compression (`method = \"%s\"`) needs OpenJPEG.", method),
      i = "This build of dicomtk was compiled without it.",
      i = paste(
        "Install OpenJPEG (`brew install openjpeg`,",
        "`apt install libopenjp2-7-dev`, `dnf install openjpeg2-devel`)",
        "and reinstall dicomtk from source."
      )
    ))
  }

  lossless <- method == "j2k"
  if (!lossless) {
    if (!is.numeric(ratio) || length(ratio) != 1L || is.na(ratio) || ratio <= 1) {
      rlang::abort("`ratio` must be a single number greater than 1.")
    }
  }
  cpp_dcm_transcode_j2k(path, out_path, lossless = lossless,
                        rate = if (lossless) 0 else as.numeric(ratio))
  invisible(out_path)
}

#' Decompress an Encapsulated DICOM File
#'
#' Decompresses an encapsulated DICOM file into standard Explicit VR Little
#' Endian (`1.2.840.10008.1.2.1`) uncompressed DICOM.
#'
#' The decoder is chosen from the file's transfer syntax:
#'
#' * **Native** (always available): RLE Lossless (`1.2.840.10008.1.2.5`),
#'   Deflated Explicit VR (`1.2.840.10008.1.2.1.99`) and files that are
#'   already uncompressed.
#' * **Native, with OpenJPEG**: when `dicomtk` was compiled against OpenJPEG,
#'   JPEG 2000 (`.4.90`, `.4.91`) is also decoded in-process, and with
#'   OpenJPEG >= 2.5.0 so is HTJ2K (`.4.201`, `.4.202`, `.4.203`). See
#'   *JPEG 2000 and HTJ2K* below.
#' * **DCMTK library**: when `dicomtk` was compiled against DCMTK (see
#'   [dicom_codecs()]), any transfer syntax with a registered DCMTK decoder,
#'   e.g. JPEG Baseline/Extended/Lossless and JPEG-LS, is decoded in-process.
#' * **DCMTK command-line tools**: otherwise the DCMTK installation on your
#'   system is used (`dcmdjpeg` for JPEG, `dcmdjpls` for JPEG-LS, `dcmdrle`
#'   for RLE, `dcmconv` for Deflated). Binaries are looked up in
#'   `getOption("dicomtk.dcmtk_bin")`, then the `DCMTK_BIN` environment
#'   variable, then the `PATH`.
#'
#' So JPEG-compressed images decode with whatever your DCMTK supports.
#'
#' @section JPEG 2000 and HTJ2K:
#' DCMTK's own JPEG 2000 module (`dcmjp2k`) is a commercial OFFIS product and
#' is not part of the open-source toolkit, so installing DCMTK does *not* give
#' you `.4.90`/`.4.91`. `dicomtk` uses
#' [OpenJPEG](https://www.openjpeg.org) (BSD-2-Clause) instead, as an optional
#' build-time dependency. It decodes all of these and encodes `.4.90`/`.4.91`.
#'
#' Install OpenJPEG, then reinstall `dicomtk` **from source** so `configure`
#' picks it up:
#'
#' * macOS: `brew install openjpeg`
#' * Debian/Ubuntu: `apt install libopenjp2-7-dev`
#' * Fedora/RHEL: `dnf install openjpeg2-devel`
#' * Windows (Rtools): `pacman -S mingw-w64-ucrt-x86_64-openjpeg2`
#'
#' `configure` finds it via `pkg-config`, failing that by searching the usual
#' prefixes; `OPENJPEG_CFLAGS` and `OPENJPEG_LIBS` override the search, and
#' `DICOMTK_DISABLE_OPENJPEG=1` skips it. Check the result with
#' `dicom_capabilities(c("jpeg2000", "htj2k"))`.
#'
#' @param path Input compressed DICOM file path.
#' @param out_path Output uncompressed DICOM file path. Defaults to a temporary
#'   `.dcm` file.
#' @param backend Decoder to use: `"auto"` (default; native, then DCMTK
#'   library, then DCMTK command-line tools), `"native"`, `"library"`, or
#'   `"cli"`.
#'
#' @return Invisibly returns `out_path`.
#' @seealso [dicom_codecs()] to list which transfer syntaxes can be decoded.
#' @export
#' @examples
#' dcm_file <- system.file("extdata", "example.dcm", package = "dicomtk")
#' rle_file <- dicom_compress(dcm_file)
#' dec_file <- dicom_decompress(rle_file)
#' is_dicom(dec_file)
#' unlink(c(rle_file, dec_file))
dicom_decompress <- function(path,
                             out_path = tempfile(fileext = ".dcm"),
                             backend = c("auto", "native", "library", "cli")) {
  backend <- match.arg(backend)
  if (length(path) != 1L || !file.exists(path)) {
    rlang::abort("`path` must be a single existing DICOM file path.")
  }
  path <- normalizePath(path, mustWork = TRUE)
  ts <- dicom_transfer_syntax_of(path)
  natively <- is.na(ts) || ts %in% dicom_native_ts()

  if (backend == "auto") {
    backend <- if (natively) {
      "native"
    } else if (cpp_dcmtk_linked()) {
      "library"
    } else if (!is.null(dcmtk_cli_tool(ts))) {
      "cli"
    } else {
      hint <- if (ts %in% dicom_j2k_ts()) {
        # DCMTK's own JPEG 2000 module is a commercial OFFIS add-on, so DCMTK
        # on the PATH does not help here; OpenJPEG is the open-source route.
        c(
          i = paste(
            "JPEG 2000 and HTJ2K need OpenJPEG. Install it",
            "(`brew install openjpeg`, `apt install libopenjp2-7-dev`,",
            "`dnf install openjpeg2-devel`) and reinstall dicomtk from source."
          ),
          i = if (cpp_has_openjpeg()) {
            sprintf(paste(
              "This build links OpenJPEG %s, which predates 2.5.0 and so",
              "cannot decode HTJ2K."
            ), cpp_openjpeg_version())
          } else {
            "This build of dicomtk was compiled without OpenJPEG."
          }
        )
      } else {
        c(
          i = "Native decoding supports uncompressed, Deflated and RLE Lossless only.",
          i = paste(
            "Install DCMTK (e.g. `brew install dcmtk`, `apt install dcmtk`) so",
            "`dcmdjpeg`/`dcmdjpls` are on the PATH, or point",
            "`options(dicomtk.dcmtk_bin = )` at its bin directory."
          )
        )
      }
      rlang::abort(c(
        sprintf("No decoder available for transfer syntax %s (%s).", ts, dicom_ts_name(ts)),
        hint
      ))
    }
  }

  switch(backend,
    native = {
      if (!natively) {
        rlang::abort(sprintf(
          "The native decoder cannot decompress transfer syntax %s (%s).",
          ts, dicom_ts_name(ts)
        ))
      }
      cpp_dcm_transcode_rle(path, out_path, compress = FALSE)
    },
    library = {
      if (!cpp_dcmtk_linked()) {
        rlang::abort("dicomtk was not compiled against the DCMTK library; use `backend = \"cli\"`.")
      }
      cpp_dcmtk_lib_decompress(path, out_path)
    },
    cli = dcmtk_cli_decompress(path, out_path, ts)
  )
  invisible(out_path)
}

#' List Decodable DICOM Transfer Syntaxes
#'
#' Reports, for common compressed transfer syntaxes, which decoders available
#' in this session can decompress them via [dicom_decompress()].
#'
#' @return A [tibble::tibble] with columns `transfer_syntax`, `name`,
#'   `native`, `library` (DCMTK compiled in), `cli_tool` (DCMTK binary that
#'   would be used, or `NA`), and `decodable`.
#' @export
#' @examples
#' dicom_codecs()
dicom_codecs <- function() {
  tbl <- dicom_ts_table()
  linked <- cpp_dcmtk_linked()
  lib_ok <- linked & (grepl("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.(5[0-9]|6[0-9]|70)$", tbl$uid) |
    tbl$uid %in% dicom_native_ts() |
    (cpp_dcmtk_has_jpls() & tbl$uid %in% c("1.2.840.10008.1.2.4.80", "1.2.840.10008.1.2.4.81")))
  cli <- vapply(tbl$uid, function(u) {
    tool <- dcmtk_cli_tool(u)
    if (is.null(tool)) NA_character_ else tool
  }, character(1), USE.NAMES = FALSE)
  native <- tbl$uid %in% dicom_native_ts()
  tibble::tibble(
    transfer_syntax = tbl$uid,
    name = tbl$name,
    native = native,
    library = lib_ok,
    cli_tool = cli,
    decodable = native | lib_ok | !is.na(cli)
  )
}

# ---- internal helpers -------------------------------------------------------

#' Transfer syntaxes the in-package (native) decoder handles.
#'
#' Uncompressed, Deflated and RLE Lossless are always present. JPEG 2000 and
#' HTJ2K appear only when `dicomtk` was compiled against OpenJPEG, and HTJ2K
#' only when that OpenJPEG is >= 2.5.0.
#' @noRd
dicom_native_ts <- function() {
  ts <- c("1.2.840.10008.1.2", "1.2.840.10008.1.2.1", "1.2.840.10008.1.2.2",
          "1.2.840.10008.1.2.1.99", "1.2.840.10008.1.2.5")
  if (cpp_has_openjpeg()) {
    ts <- c(ts, "1.2.840.10008.1.2.4.90", "1.2.840.10008.1.2.4.91")
    if (cpp_has_htj2k()) {
      ts <- c(ts, "1.2.840.10008.1.2.4.201", "1.2.840.10008.1.2.4.202",
              "1.2.840.10008.1.2.4.203")
    }
  }
  ts
}

# JPEG 2000 / HTJ2K families, whether or not a decoder is available here.
dicom_j2k_ts <- function() {
  c("1.2.840.10008.1.2.4.90", "1.2.840.10008.1.2.4.91",
    "1.2.840.10008.1.2.4.201", "1.2.840.10008.1.2.4.202",
    "1.2.840.10008.1.2.4.203")
}

dicom_ts_table <- function() {
  data.frame(
    uid = c(
      "1.2.840.10008.1.2", "1.2.840.10008.1.2.1", "1.2.840.10008.1.2.2",
      "1.2.840.10008.1.2.1.99", "1.2.840.10008.1.2.5",
      "1.2.840.10008.1.2.4.50", "1.2.840.10008.1.2.4.51",
      "1.2.840.10008.1.2.4.57", "1.2.840.10008.1.2.4.70",
      "1.2.840.10008.1.2.4.80", "1.2.840.10008.1.2.4.81",
      "1.2.840.10008.1.2.4.90", "1.2.840.10008.1.2.4.91",
      "1.2.840.10008.1.2.4.201", "1.2.840.10008.1.2.4.202",
      "1.2.840.10008.1.2.4.203"
    ),
    name = c(
      "Implicit VR Little Endian", "Explicit VR Little Endian",
      "Explicit VR Big Endian", "Deflated Explicit VR Little Endian",
      "RLE Lossless",
      "JPEG Baseline (Process 1)", "JPEG Extended (Process 2 & 4)",
      "JPEG Lossless (Process 14)", "JPEG Lossless SV1 (Process 14, SV1)",
      "JPEG-LS Lossless", "JPEG-LS Near-Lossless",
      "JPEG 2000 Lossless", "JPEG 2000",
      "HTJ2K Lossless", "HTJ2K Lossless RPCL", "HTJ2K"
    ),
    stringsAsFactors = FALSE
  )
}

dicom_ts_name <- function(ts) {
  tbl <- dicom_ts_table()
  out <- tbl$name[match(ts, tbl$uid)]
  ifelse(is.na(out), "unknown transfer syntax", out)
}

dicom_transfer_syntax_of <- function(path) {
  ts <- tryCatch(
    unname(cpp_get_tag_values(path, "TransferSyntaxUID")),
    error = function(e) NA_character_
  )
  ts <- trimws(gsub("\\\\0", "", as.character(ts)[1]))
  if (length(ts) == 0L || !nzchar(ts)) NA_character_ else ts
}

# Which DCMTK command-line tool decodes `ts`, and where it lives (or NULL).
dcmtk_cli_tool <- function(ts) {
  if (is.na(ts)) return(NULL)
  tool <- if (grepl("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.(5[0-9]|6[0-9]|70)$", ts)) {
    "dcmdjpeg"
  } else if (ts %in% c("1.2.840.10008.1.2.4.80", "1.2.840.10008.1.2.4.81")) {
    "dcmdjpls"
  } else if (ts == "1.2.840.10008.1.2.5") {
    "dcmdrle"
  } else if (ts == "1.2.840.10008.1.2.1.99") {
    "dcmconv"
  } else {
    return(NULL)
  }
  bin <- dcmtk_find_bin(tool)
  if (nzchar(bin)) bin else NULL
}

dcmtk_find_bin <- function(tool) {
  exe <- if (.Platform$OS.type == "windows") paste0(tool, ".exe") else tool
  dirs <- c(getOption("dicomtk.dcmtk_bin", ""), Sys.getenv("DCMTK_BIN", ""))
  for (d in dirs[nzchar(dirs)]) {
    cand <- file.path(path.expand(d), exe)
    if (file.exists(cand)) return(normalizePath(cand))
  }
  unname(Sys.which(tool))
}

dcmtk_cli_decompress <- function(path, out_path, ts) {
  bin <- dcmtk_cli_tool(ts)
  if (is.null(bin)) {
    rlang::abort(sprintf(
      "No DCMTK command-line decoder found for transfer syntax %s (%s).",
      ts, dicom_ts_name(ts)
    ))
  }
  res <- suppressWarnings(system2(
    bin,
    args = c("+te", shQuote(path), shQuote(out_path)),
    stdout = TRUE, stderr = TRUE
  ))
  status <- attr(res, "status")
  if ((!is.null(status) && status != 0L) || !file.exists(out_path)) {
    rlang::abort(c(
      sprintf("`%s` failed to decompress %s.", basename(bin), path),
      x = paste(res, collapse = "\n")
    ))
  }
  invisible(out_path)
}
