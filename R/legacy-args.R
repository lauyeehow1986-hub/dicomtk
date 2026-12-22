# Internal helpers that translate arguments of the original `dcmtk` R package
# (which shelled out to DCMTK command-line programs) into the formats that
# `dicomtk` requires, and signal deprecations via lifecycle.
#
# Policy:
# * Renamed arguments warn (`lifecycle::deprecate_warn()`) and are passed on.
# * Translatable arguments warn and are converted to dicomtk's format:
#   tags -> "(GGGG,EEEE)" upper-case hex, dates -> "YYYYMMDD", times -> "HHMMSS".
# * DCMTK command-line flag strings have no equivalent: a non-empty value is an
#   error (`lifecycle::deprecate_stop()`); an empty/no-op value only warns.

legacy_when <- "0.7.0"

legacy_no_cli <- "dicomtk does not pass flags to DCMTK command-line programs."

# Warn about (or reject) a deprecated DCMTK flag-string argument.
# `allow` lists values that were no-ops (e.g. the old default) and only warn.
legacy_flag_arg <- function(value, what, details = NULL, allow = character(),
                            user_env = rlang::caller_env(2)) {
  flags <- trimws(as.character(unlist(value)))
  flags <- flags[!is.na(flags) & nzchar(flags)]
  flags <- unlist(strsplit(flags, "[[:space:]]+"))
  if (length(setdiff(flags, allow)) == 0L) {
    lifecycle::deprecate_warn(
      legacy_when, what,
      details = c(i = paste("It is ignored:", legacy_no_cli), details),
      user_env = user_env
    )
    return(invisible(NULL))
  }
  lifecycle::deprecate_stop(
    legacy_when, what,
    details = c(
      x = sprintf("DCMTK command-line flags cannot be applied: `%s`.", paste(flags, collapse = " ")),
      i = legacy_no_cli,
      details
    )
  )
}

# Warn that a deprecated non-flag argument (e.g. a verbosity switch) is ignored.
legacy_ignored_arg <- function(what, details = NULL, user_env = rlang::caller_env(2)) {
  lifecycle::deprecate_warn(
    legacy_when, what,
    details = c(i = "It is ignored.", details),
    user_env = user_env
  )
}

legacy_looks_like_flags <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) &&
    (!nzchar(trimws(x)) || grepl("^[-+]", trimws(x)))
}

# The original dcmtk used `fn(file, opts, outfile)`; dicomtk uses
# `fn(file, out, opts)`. If the output slot received a flag string by
# position, swap the two so the flag-string policy applies to it.
legacy_unswap_opts <- function(out, opts, out_missing) {
  if (!out_missing && legacy_looks_like_flags(out)) {
    new_out <- if (lifecycle::is_present(opts)) opts else NULL
    return(list(out = new_out, opts = out, swapped = TRUE))
  }
  list(out = out, opts = opts, swapped = FALSE)
}

# Normalise tags to dicomtk's "(GGGG,EEEE)" upper-case hex form. Accepts
# "(gggg,eeee)", "gggg,eeee", "ggggeeee" and exact dictionary keywords.
legacy_tag <- function(x, arg) {
  x <- trimws(as.character(unlist(x)))
  hex <- "^\\(?([0-9A-Fa-f]{4})\\s*,?\\s*([0-9A-Fa-f]{4})\\)?$"
  is_hex <- grepl(hex, x)
  out <- x
  out[is_hex] <- toupper(sub(hex, "(\\1,\\2)", x[is_hex]))
  for (i in which(!is_hex)) {
    hit <- if (grepl("^[A-Za-z][A-Za-z0-9]*$", x[i])) cpp_dict_lookup(x[i]) else NULL
    hit <- if (is.null(hit)) character() else hit$tag[hit$keyword == x[i]]
    if (length(hit) != 1L) {
      cli::cli_abort(c(
        "{.arg {arg}} contains {.val {x[i]}}, which is not a DICOM tag.",
        i = "Use {.val (GGGG,EEEE)} hex tags (e.g. {.val (0010,0010)}) or exact keywords."
      ), call = NULL)
    }
    out[i] <- toupper(hit)
  }
  out
}

legacy_is_tag <- function(x) {
  is.character(x) && length(x) > 0L &&
    all(grepl("^\\(?[0-9A-Fa-f]{4}\\s*,?\\s*[0-9A-Fa-f]{4}\\)?$", trimws(x)))
}

# Named vector/list of tag = value -> named list keyed by "(GGGG,EEEE)".
legacy_tag_values <- function(x, arg) {
  nms <- names(x)
  if (is.null(nms) || any(is.na(nms) | !nzchar(nms))) {
    cli::cli_abort(c(
      "{.arg {arg}} must be named by tag, e.g. {.code c(\"(0010,0010)\" = \"ANON\")}."
    ), call = NULL)
  }
  vals <- lapply(unname(as.list(x)), function(v) {
    if (inherits(v, c("Date", "POSIXt"))) format(as.Date(v), "%Y%m%d") else as.character(v)
  })
  stats::setNames(vals, legacy_tag(nms, arg))
}

legacy_is_date_like <- function(x) {
  inherits(x, c("Date", "POSIXt")) ||
    (is.character(x) && length(x) == 1L && !is.na(x) &&
      grepl("^\\d{8}$|^\\d{4}-\\d{2}-\\d{2}$", x))
}

# Parse a single date given as Date/POSIXt or "YYYYMMDD"/"YYYY-MM-DD"/"YYYY/MM/DD".
legacy_as_date <- function(x, arg) {
  d <- if (inherits(x, c("Date", "POSIXt"))) {
    as.Date(x)
  } else if (is.numeric(x)) {
    as.Date(x, origin = "1970-01-01")
  } else {
    x <- as.character(x)
    as.Date(x, tryFormats = c("%Y%m%d", "%Y-%m-%d", "%Y/%m/%d"), optional = TRUE)
  }
  if (length(d) != 1L || is.na(d)) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a single date.",
      i = "Use a {.cls Date} or a {.val YYYYMMDD} / {.val YYYY-MM-DD} string."
    ), call = NULL)
  }
  d
}

# DICOM DA value ("YYYYMMDD").
legacy_da <- function(x, arg) format(legacy_as_date(x, arg), "%Y%m%d")

# DICOM TM value ("HH", "HHMM", "HHMMSS" or "HHMMSS.ffffff"); colons allowed.
legacy_tm <- function(x, arg) {
  if (inherits(x, "POSIXt")) return(format(x, "%H%M%S"))
  tm <- gsub(":", "", trimws(as.character(x)))
  ok <- length(tm) == 1L && !is.na(tm) &&
    grepl("^([01][0-9]|2[0-3])([0-5][0-9]([0-5][0-9](\\.[0-9]{1,6})?)?)?$", tm)
  if (!ok) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a single DICOM time.",
      i = "Use {.val HHMMSS} (optionally {.val HHMMSS.ffffff}) or {.val HH:MM:SS}."
    ), call = NULL)
  }
  tm
}

legacy_flag <- function(x, arg) {
  if (!(is.logical(x) && length(x) == 1L && !is.na(x))) {
    cli::cli_abort("{.arg {arg}} must be {.code TRUE} or {.code FALSE}.", call = NULL)
  }
  x
}

# Resolve `out_path` for functions whose `dcmtk` ancestor had the signature
# `fn(file, opts = "", outfile = NULL)`: handles the old positional order, the
# `outfile` -> `out_path` rename, and the `opts` flag-string policy.
legacy_out_path <- function(fn, out_path, out_missing, opts, outfile,
                            user_env = rlang::caller_env(2)) {
  a <- legacy_unswap_opts(out_path, opts, out_missing)
  if (a$swapped) {
    out_path <- a$out
    out_missing <- is.null(out_path)
    # The positional value in the opts slot was dcmtk's `outfile`.
    if (!is.null(out_path)) {
      lifecycle::deprecate_warn(
        legacy_when, paste0(fn, "(outfile)"), paste0(fn, "(out_path)"),
        details = "The `dcmtk` positional order `(file, opts, outfile)` is deprecated.",
        user_env = user_env
      )
    }
  }
  if (lifecycle::is_present(a$opts)) {
    legacy_flag_arg(a$opts, paste0(fn, "(opts)"), user_env = user_env)
  }
  if (lifecycle::is_present(outfile)) {
    lifecycle::deprecate_warn(
      legacy_when, paste0(fn, "(outfile)"), paste0(fn, "(out_path)"),
      user_env = user_env
    )
    if (!out_missing) {
      cli::cli_abort("Supply {.arg out_path} or the deprecated {.arg outfile}, not both.", call = NULL)
    }
    out_path <- if (is.null(outfile)) NULL else path.expand(outfile)
  }
  out_path
}
