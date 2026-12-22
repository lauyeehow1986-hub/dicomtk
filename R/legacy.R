#' Legacy Compatibility Functions from `dcmtk`
#'
#' Backward-compatible wrappers for functions in the original `dcmtk` R package
#' (`dcmdump`, `dcmdump_full`, `dcmhd`, `wide_hdr`, `burned_annot`, `dcmodify`,
#' `dcm_anon`, `dcm_subtract_date`, `dcmj2pnm`, `dcmdjpeg`, `dcmdrle`,
#' `dcmcrle`, `check_dcmtk_cmd`), now powered by the native `dicomtk` C++17
#' engine without requiring external CLI binaries.
#'
#' @section Migrating from `dcmtk`:
#' Arguments of the original `dcmtk` functions are still accepted but are
#' `r lifecycle::badge("deprecated")` and emit a [lifecycle::deprecate_warn()]
#' warning:
#'
#' * **Translatable arguments** are converted to the format `dicomtk` requires
#'   and passed to the modern equivalent. Tags become upper-case `"(GGGG,EEEE)"`
#'   (exact keywords such as `"PatientName"` are resolved), dates become
#'   `"YYYYMMDD"` and times `"HHMMSS"`. For example, `dcm_anon(rem_tags = )`
#'   becomes `dicom_anonymize(extra_remove_tags = )`, and
#'   `dcm_subtract_date(base_date, origin)` becomes `shift_days = origin - base_date`.
#' * **DCMTK command-line flag strings** (`opts`, `frontopts`, `add_opts`) have
#'   no equivalent because `dicomtk` does not pass flags to DCMTK programs. A
#'   non-empty value is an error ([lifecycle::deprecate_stop()]); an empty string, or the
#'   old no-op default, only warns.
#' * The old positional order `fn(file, opts, outfile)` of `dcmcrle()`,
#'   `dcmdrle()`, `dcm2xml()` and `dcm2pdf()` is detected and handled.
#'
#' @param file Path to DICOM file(s).
#' @param outfile Output file path. `NULL` writes to a temporary file.
#' @param opts,frontopts `r lifecycle::badge("deprecated")` DCMTK command-line
#'   flag strings. Non-empty values are an error.
#' @param verbose `r lifecycle::badge("deprecated")` Ignored.
#' @param ... Additional arguments passed to modern `dicomtk` equivalents.
#'
#' @return
#' Return values depend on the specific legacy wrapper function called:
#' \describe{
#'   \item{`dcmdump`}{Character vector formatted similarly to CLI `dcmdump` output
#'     with tag, VR, value, length, VM, and keyword.}
#'   \item{`dcmdump_full`}{A [tibble::tibble] containing full header and nested
#'     sequence items as returned by [read_dicom()].}
#'   \item{`dcmhd`}{A [tibble::tibble] containing the top-level DICOM header elements.}
#'   \item{`wide_hdr`}{A wide [tibble::tibble] with one row per file and columns
#'     corresponding to DICOM element keywords.}
#'   \item{`burned_annot`}{Character scalar value of the `BurnedInAnnotation (0028,0301)` tag.}
#'   \item{`dcmodify`}{Character vector of modified DICOM file paths as returned
#'     by [dicom_modify()].}
#'   \item{`dcm_anon`, `dcm_subtract_date`}{Character vector of anonymized DICOM
#'     file paths as returned by [dicom_anonymize()].}
#'   \item{`dcmj2pnm`}{Character path to the rendered output PNG file as returned
#'     by [dicom_to_png()].}
#'   \item{`dcmdjpeg`, `dcmdrle`}{Character path to the decompressed DICOM file
#'     as returned by [dicom_decompress()].}
#'   \item{`dcmcrle`}{Character path to the compressed DICOM file as returned
#'     by [dicom_compress()].}
#'   \item{`check_dcmtk_cmd`}{Logical `TRUE` indicating the native DCMTK engine
#'     is available.}
#' }
#' @name legacy-dcmtk
#' @aliases legacy-dcmtk dcmdump dcmdump_full dcmhd wide_hdr burned_annot dcmodify dcm_anon dcm_subtract_date dcmj2pnm dcmdjpeg dcmdrle dcmcrle check_dcmtk_cmd
NULL

#' @rdname legacy-dcmtk
#' @export
dcmdump <- function(file,
                    opts = lifecycle::deprecated(),
                    frontopts = lifecycle::deprecated(),
                    verbose = lifecycle::deprecated(),
                    ...) {
  legacy_cli_args("dcmdump", opts, frontopts, verbose, user_env = rlang::caller_env())
  hdr <- read_dicom(file)
  sprintf("%s %s [%s] # %d, %s %s",
          hdr$tag, hdr$vr, hdr$value, hdr$length, hdr$vm, hdr$keyword)
}

#' @rdname legacy-dcmtk
#' @export
dcmdump_full <- function(file,
                         opts = lifecycle::deprecated(),
                         frontopts = lifecycle::deprecated(),
                         verbose = lifecycle::deprecated(),
                         ...) {
  legacy_cli_args("dcmdump_full", opts, frontopts, verbose, user_env = rlang::caller_env())
  read_dicom(file, include_sequences = TRUE)
}

#' @rdname legacy-dcmtk
#' @export
dcmhd <- function(file, ...) {
  read_dicom_header(file = file, ...)
}

#' @rdname legacy-dcmtk
#' @param hdr A header data frame or tibble returned by [read_dicom_header()],
#'   or DICOM file path(s).
#' @param keep_tags `r lifecycle::badge("deprecated")` Tags to keep. Filter
#'   the long header (e.g. with [dplyr::filter()]) before calling `wide_hdr()`.
#' @export
wide_hdr <- function(hdr, keep_tags = lifecycle::deprecated(), ...) {
  if (lifecycle::is_present(keep_tags)) {
    lifecycle::deprecate_warn(
      legacy_when, "wide_hdr(keep_tags)",
      details = "Filter the long header first, e.g. `dplyr::filter(hdr, tag %in% tags)`."
    )
    keep <- legacy_tag(keep_tags, "keep_tags")
    if (is.character(hdr)) {
      hdr <- read_dicom(hdr)
    }
    hdr <- hdr[toupper(hdr$tag) %in% keep, , drop = FALSE]
  }
  if (is.character(hdr)) {
    return(read_dicom(hdr, wide = TRUE))
  }
  name_col <- if ("keyword" %in% names(hdr)) "keyword" else "name"
  hdr |>
    dplyr::filter(!is.na(.data[[name_col]]), nzchar(.data[[name_col]])) |>
    dplyr::select("file", dplyr::all_of(name_col), "value") |>
    tidyr::pivot_wider(
      id_cols = "file",
      names_from = dplyr::all_of(name_col),
      values_from = "value",
      values_fn = function(x) paste(unique(x[nzchar(x)]), collapse = "; ")
    )
}

#' @rdname legacy-dcmtk
#' @export
burned_annot <- function(file, ...) {
  unname(dicom_tag_value(file, "(0028,0301)"))
}

#' @rdname legacy-dcmtk
#' @param tags Named list of tags and values to modify.
#' @export
dcmodify <- function(file,
                     tags = list(),
                     outfile = file,
                     opts = lifecycle::deprecated(),
                     frontopts = lifecycle::deprecated(),
                     verbose = lifecycle::deprecated(),
                     ...) {
  legacy_cli_args(
    "dcmodify", opts, frontopts, verbose,
    details = c(i = paste(
      "Use `tags = list(\"(0010,0010)\" = \"ANON\")` for `-m`/`-i`, and",
      "`dicom_modify(delete_tags = )` for `-e`."
    )),
    user_env = rlang::caller_env()
  )
  dicom_modify(path = file, tags = tags, out_path = outfile, ...)
}

#' @rdname legacy-dcmtk
#' @param rem_tags `r lifecycle::badge("deprecated")` Tags to remove; use
#'   `extra_remove_tags` (see [dicom_anonymize()]).
#' @param mod_tags,insert_tags `r lifecycle::badge("deprecated")` Named
#'   `c(tag = value)` to modify / insert; use `replace_tags`.
#' @param new_uids `r lifecycle::badge("deprecated")` Use `regenerate_uids`.
#' @param new_date,new_time `r lifecycle::badge("deprecated")` Value written to
#'   every `DA` / `TM` element; use `replace_tags`.
#' @param verbose_flag `r lifecycle::badge("deprecated")` Ignored.
#' @export
dcm_anon <- function(file,
                     outfile = NULL,
                     rem_tags = lifecycle::deprecated(),
                     mod_tags = lifecycle::deprecated(),
                     insert_tags = lifecycle::deprecated(),
                     new_uids = lifecycle::deprecated(),
                     new_date = lifecycle::deprecated(),
                     new_time = lifecycle::deprecated(),
                     verbose_flag = lifecycle::deprecated(),
                     ...) {
  args <- list(...)
  # Old positional form: dcm_anon(file, rem_tags, ...)
  if (!is.null(outfile) && (length(outfile) > 1L || legacy_is_tag(outfile))) {
    if (lifecycle::is_present(rem_tags)) {
      cli::cli_abort("{.arg outfile} looks like a tag vector and {.arg rem_tags} is also given.")
    }
    rem_tags <- outfile
    outfile <- NULL
  }
  if (lifecycle::is_present(rem_tags)) {
    lifecycle::deprecate_warn(legacy_when, "dcm_anon(rem_tags)", "dicom_anonymize(extra_remove_tags)")
    args$extra_remove_tags <- unique(c(args$extra_remove_tags, legacy_tag(rem_tags, "rem_tags")))
  }
  if (lifecycle::is_present(new_uids)) {
    lifecycle::deprecate_warn(legacy_when, "dcm_anon(new_uids)", "dicom_anonymize(regenerate_uids)")
    args$regenerate_uids <- legacy_flag(new_uids, "new_uids")
  }
  if (lifecycle::is_present(verbose_flag)) {
    legacy_ignored_arg("dcm_anon(verbose_flag)")
  }

  # Precedence matches dcmtk: insert < modify < new_date/new_time.
  replace <- list()
  if (lifecycle::is_present(insert_tags)) {
    lifecycle::deprecate_warn(legacy_when, "dcm_anon(insert_tags)", "dicom_anonymize(replace_tags)")
    replace <- c(replace, legacy_tag_values(insert_tags, "insert_tags"))
  }
  if (lifecycle::is_present(mod_tags)) {
    lifecycle::deprecate_warn(legacy_when, "dcm_anon(mod_tags)", "dicom_anonymize(replace_tags)")
    replace <- c(replace, legacy_tag_values(mod_tags, "mod_tags"))
  }
  if (lifecycle::is_present(new_date) || lifecycle::is_present(new_time)) {
    hdr <- read_dicom(file)
    hdr <- hdr[hdr$depth == 0L, , drop = FALSE]
    if (lifecycle::is_present(new_date)) {
      lifecycle::deprecate_warn(legacy_when, "dcm_anon(new_date)", "dicom_anonymize(replace_tags)")
      da <- legacy_da(new_date, "new_date")
      tg <- unique(hdr$tag[hdr$vr == "DA"])
      replace <- c(replace, stats::setNames(as.list(rep(da, length(tg))), tg))
    }
    if (lifecycle::is_present(new_time)) {
      lifecycle::deprecate_warn(legacy_when, "dcm_anon(new_time)", "dicom_anonymize(replace_tags)")
      tm <- legacy_tm(new_time, "new_time")
      tg <- unique(hdr$tag[hdr$vr == "TM"])
      replace <- c(replace, stats::setNames(as.list(rep(tm, length(tg))), tg))
    }
  }
  if (length(replace) > 0L) {
    replace <- c(as.list(args$replace_tags), replace)
    args$replace_tags <- replace[!duplicated(names(replace), fromLast = TRUE)]
  }
  do.call(dicom_anonymize, c(list(path = file, out_path = outfile), args))
}

#' @rdname legacy-dcmtk
#' @param shift_days Integer number of days to shift dates (default `-365L`).
#' @param base_date,origin `r lifecycle::badge("deprecated")` Dates were mapped
#'   as `date - base_date + origin`; now `shift_days = origin - base_date`.
#'   `origin` defaults to `1900-01-01`, as in `dcmtk`.
#' @param date_tags `r lifecycle::badge("deprecated")` Not supported: every `DA`
#'   element is shifted. Supplying it is an error.
#' @export
dcm_subtract_date <- function(file,
                              outfile = NULL,
                              shift_days = -365L,
                              base_date = lifecycle::deprecated(),
                              origin = lifecycle::deprecated(),
                              date_tags = lifecycle::deprecated(),
                              ...) {
  # Old positional form: dcm_subtract_date(file, base_date, origin)
  if (!is.null(outfile) && legacy_is_date_like(outfile)) {
    if (lifecycle::is_present(base_date)) {
      cli::cli_abort("{.arg outfile} looks like a date and {.arg base_date} is also given.")
    }
    base_date <- outfile
    outfile <- NULL
    if (!missing(shift_days) && legacy_is_date_like(shift_days) && !lifecycle::is_present(origin)) {
      origin <- shift_days
      shift_days <- -365L
    }
  }
  if (lifecycle::is_present(date_tags)) {
    lifecycle::deprecate_stop(
      legacy_when, "dcm_subtract_date(date_tags)",
      details = c(
        x = "dicomtk shifts every DA element; restricting to a subset is not supported.",
        i = "Use `dicom_modify()` to set individual date tags."
      )
    )
  }
  if (lifecycle::is_present(base_date)) {
    lifecycle::deprecate_warn(
      legacy_when, "dcm_subtract_date(base_date)", "dcm_subtract_date(shift_days)",
      details = "Use `shift_days = as.integer(origin - base_date)`."
    )
    if (!missing(shift_days) && !legacy_is_date_like(shift_days)) {
      cli::cli_abort("Supply either {.arg shift_days} or {.arg base_date}, not both.")
    }
    o <- if (lifecycle::is_present(origin)) {
      lifecycle::deprecate_warn(legacy_when, "dcm_subtract_date(origin)", "dcm_subtract_date(shift_days)")
      legacy_as_date(origin, "origin")
    } else {
      as.Date("1900-01-01")
    }
    shift_days <- as.integer(o - legacy_as_date(base_date, "base_date"))
  } else if (lifecycle::is_present(origin)) {
    cli::cli_abort("{.arg origin} is only used together with {.arg base_date}; use {.arg shift_days}.")
  }
  dicom_anonymize(path = file, out_path = outfile, shift_days = shift_days, ...)
}

#' @rdname legacy-dcmtk
#' @export
dcmj2pnm <- function(file, outfile = tempfile(fileext = ".png"),
                     opts = lifecycle::deprecated(), ...) {
  if (lifecycle::is_present(opts)) {
    legacy_flag_arg(
      opts, "dcmj2pnm(opts)",
      details = c(i = "Use `dicom_to_png(window = , frame = , width = , height = )`."),
      allow = c("--write-png", "+on")
    )
  }
  dicom_to_png(path = file, out_path = outfile, ...)
}

#' @rdname legacy-dcmtk
#' @export
dcmdjpeg <- function(file,
                     outfile = NULL,
                     opts = lifecycle::deprecated(),
                     frontopts = lifecycle::deprecated(),
                     verbose = lifecycle::deprecated(),
                     ...) {
  legacy_cli_args("dcmdjpeg", opts, frontopts, verbose, user_env = rlang::caller_env())
  if (is.null(outfile)) outfile <- tempfile(fileext = ".dcm")
  # JPEG decoding is delegated to DCMTK (linked library or `dcmdjpeg` binary).
  dicom_decompress(path = file, out_path = path.expand(outfile))
}

#' @rdname legacy-dcmtk
#' @export
dcmdrle <- function(file, outfile = NULL, opts = lifecycle::deprecated(), ...) {
  a <- legacy_unswap_opts(outfile, opts, missing(outfile))
  if (lifecycle::is_present(a$opts)) {
    legacy_flag_arg(a$opts, "dcmdrle(opts)")
  }
  out <- if (is.null(a$out)) tempfile(fileext = ".dcm") else path.expand(a$out)
  dicom_decompress(path = file, out_path = out)
}

#' @rdname legacy-dcmtk
#' @export
dcmcrle <- function(file, outfile = NULL, opts = lifecycle::deprecated(), ...) {
  a <- legacy_unswap_opts(outfile, opts, missing(outfile))
  if (lifecycle::is_present(a$opts)) {
    legacy_flag_arg(a$opts, "dcmcrle(opts)")
  }
  out <- if (is.null(a$out)) tempfile(fileext = ".dcm") else path.expand(a$out)
  dicom_compress(path = file, out_path = out, method = "rle")
}

#' @rdname legacy-dcmtk
#' @param cmd Command name.
#' @export
check_dcmtk_cmd <- function(cmd = "dcmdump") {
  have_dcmtk()
}

# opts / frontopts flag strings and the verbose switch of dcmtk_cmd()-based
# wrappers.
legacy_cli_args <- function(fn, opts, frontopts, verbose, details = NULL,
                            user_env = rlang::caller_env(2)) {
  if (lifecycle::is_present(opts)) {
    legacy_flag_arg(opts, paste0(fn, "(opts)"), details = details, user_env = user_env)
  }
  if (lifecycle::is_present(frontopts)) {
    legacy_flag_arg(frontopts, paste0(fn, "(frontopts)"), details = details, user_env = user_env)
  }
  if (lifecycle::is_present(verbose)) {
    legacy_ignored_arg(paste0(fn, "(verbose)"), user_env = user_env)
  }
  invisible(NULL)
}
