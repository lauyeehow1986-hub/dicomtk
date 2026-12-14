# Deprecated arguments carried over from the original `dcmtk` package.

dcm <- function() system.file("extdata", "example.dcm", package = "dicomtk")

local_dep_warnings <- function(env = parent.frame()) {
  withr::local_options(lifecycle_verbosity = "warning", .local_envir = env)
}

# Evaluate `expr`, returning its value with all warning messages attached so
# tests can assert on every deprecation it raises.
with_warnings <- function(expr) {
  msgs <- character()
  value <- withCallingHandlers(expr, warning = function(w) {
    msgs <<- c(msgs, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  list(value = value, warnings = msgs)
}

# ---- renames ----------------------------------------------------------------

test_that("dcm2xml(outfile) is renamed to out_path and honoured", {
  local_dep_warnings()
  out <- tempfile(fileext = ".xml")
  on.exit(unlink(out))
  lifecycle::expect_deprecated(res <- dcm2xml(dcm(), outfile = out), "out_path")
  expect_equal(as.character(res), out)
  expect_true(file.exists(out))
  expect_error(suppressWarnings(dcm2xml(dcm(), out_path = out, outfile = out)), "not both")
})

test_that("dcmtk positional order dcm2xml(file, opts, outfile) is detected", {
  local_dep_warnings()
  out <- tempfile(fileext = ".xml")
  on.exit(unlink(out))
  r <- with_warnings(dcm2xml(dcm(), "", out))
  expect_match(r$warnings, "`opts` argument of `dcm2xml\\(\\)`", all = FALSE)
  expect_match(r$warnings, "`out_path` argument instead", all = FALSE)
  expect_equal(as.character(r$value), out)
  expect_true(file.exists(out))
})

test_that("dcm2pdf(outfile) is renamed to out_path", {
  local_dep_warnings()
  # No PDF in the example file, so it errors after the rename is resolved.
  lifecycle::expect_deprecated(
    expect_error(dcm2pdf(dcm(), outfile = tempfile(fileext = ".pdf")), "Encapsulated Document"),
    "out_path"
  )
})

# ---- flag strings -----------------------------------------------------------

test_that("non-empty DCMTK flag strings are errors", {
  local_dep_warnings()
  lifecycle::expect_defunct(dcm2xml(dcm(), opts = "+Wb"))
  lifecycle::expect_defunct(dcmcrle(dcm(), opts = "-v"))
  lifecycle::expect_defunct(dcmcrle(dcm(), "-v", tempfile()))
  lifecycle::expect_defunct(dcmdrle(dcm(), opts = "-v"))
  lifecycle::expect_defunct(dcmdjpeg(dcm(), frontopts = "+cl"))
  lifecycle::expect_defunct(dcmdump(dcm(), opts = "+P 0010,0010"))
  lifecycle::expect_defunct(dcmdump_full(dcm(), frontopts = "-q"))
  lifecycle::expect_defunct(dcmodify(dcm(), opts = '-m "(0010,0010)=X"'))
  lifecycle::expect_defunct(dcmj2pnm(dcm(), opts = "--write-png +Wm"))
  lifecycle::expect_defunct(read_dicom_header(dcm(), add_opts = "+P 0010,0010"))
  expect_error(dcmodify(dcm(), opts = "-m x"), "tags = list", class = "defunctError")
})

test_that("empty or no-op flag strings only warn", {
  local_dep_warnings()
  out <- NULL
  lifecycle::expect_deprecated(out <- dcmcrle(dcm(), opts = ""))
  on.exit(unlink(out), add = TRUE)
  expect_equal(unname(dicom_tag_value(out, "TransferSyntaxUID")), "1.2.840.10008.1.2.5")
  lifecycle::expect_deprecated(dcm2xml(dcm(), opts = ""))
  lifecycle::expect_deprecated(read_dicom_header(dcm(), add_opts = ""))
  png <- tempfile(fileext = ".png")
  on.exit(unlink(png), add = TRUE)
  lifecycle::expect_deprecated(dcmj2pnm(dcm(), png, opts = "--write-png"))
  lifecycle::expect_deprecated(dcmdump(dcm(), verbose = TRUE))
})

test_that("old positional dcmcrle(file, '', outfile) still writes outfile", {
  local_dep_warnings()
  out <- tempfile(fileext = ".dcm")
  on.exit(unlink(out))
  lifecycle::expect_deprecated(res <- dcmcrle(dcm(), "", out))
  expect_equal(res, out)
  expect_true(file.exists(out))
})

test_that("outfile = NULL (old default) writes a temporary file", {
  rle <- dcmcrle(dcm(), outfile = NULL)
  dec <- dcmdrle(rle, outfile = NULL)
  dj <- dcmdjpeg(dcm(), outfile = NULL)
  on.exit(unlink(c(rle, dec, dj)))
  expect_true(all(file.exists(c(rle, dec, dj))))
})

# ---- translatable arguments -------------------------------------------------

test_that("legacy_tag() normalises tags to dicomtk's (GGGG,EEEE) form", {
  expect_equal(
    dicomtk:::legacy_tag(c("(0040,a040)", "0010,0010", "00100020", "PatientName"), "x"),
    c("(0040,A040)", "(0010,0010)", "(0010,0020)", "(0010,0010)")
  )
  expect_error(dicomtk:::legacy_tag("not a tag", "x"), "not a DICOM tag")
  expect_error(dicomtk:::legacy_tag("Patient", "x"), "not a DICOM tag")
})

test_that("legacy date/time values are converted to DA/TM format", {
  expect_equal(dicomtk:::legacy_da("2020-03-04", "d"), "20200304")
  expect_equal(dicomtk:::legacy_da(as.Date("2020-03-04"), "d"), "20200304")
  expect_equal(dicomtk:::legacy_da("20200304", "d"), "20200304")
  expect_error(dicomtk:::legacy_da("2020-13-40", "d"), "single date")
  expect_equal(dicomtk:::legacy_tm("12:30:05", "t"), "123005")
  expect_equal(dicomtk:::legacy_tm("1230", "t"), "1230")
  expect_error(dicomtk:::legacy_tm("25:00", "t"), "DICOM time")
})

test_that("dcm_anon() maps rem_tags, mod_tags, insert_tags, new_uids, new_date, new_time", {
  local_dep_warnings()
  withr::local_options(lifecycle_verbosity = "quiet")
  src <- dcm()
  uid0 <- unname(dicom_tag_value(src, "SOPInstanceUID"))
  out <- dcm_anon(
    src,
    rem_tags = "(0008,0080)",                     # InstitutionName
    mod_tags = c("(0008,103e)" = "MOD SERIES"),   # lower-case hex accepted
    insert_tags = c("(0018,1030)" = "INSERTED"),  # ProtocolName
    new_uids = FALSE,
    new_date = "2001-02-03",
    new_time = "04:05:06"
  )
  on.exit(unlink(out))
  v <- dicom_tag_value(out, c("InstitutionName", "SeriesDescription", "ProtocolName",
                               "SOPInstanceUID", "StudyDate", "StudyTime"))
  expect_true(is.na(v[["InstitutionName"]]) || !nzchar(v[["InstitutionName"]]))
  expect_equal(v[["SeriesDescription"]], "MOD SERIES")
  expect_equal(v[["ProtocolName"]], "INSERTED")
  expect_equal(v[["SOPInstanceUID"]], uid0)
  expect_equal(v[["StudyDate"]], "20010203")
  expect_equal(v[["StudyTime"]], "040506")
})

test_that("dcm_anon() emits deprecation warnings and validates formats", {
  local_dep_warnings()
  r <- with_warnings(dcm_anon(dcm(), rem_tags = "(0008,0080)"))
  expect_match(r$warnings, "`rem_tags` argument of `dcm_anon\\(\\)`.*extra_remove_tags", all = FALSE)
  unlink(r$value)
  r <- with_warnings(dcm_anon(dcm(), new_uids = TRUE))
  expect_match(r$warnings, "`new_uids`.*regenerate_uids", all = FALSE)
  unlink(r$value)
  r <- with_warnings(dcm_anon(dcm(), verbose_flag = TRUE))
  expect_match(r$warnings, "`verbose_flag` argument of `dcm_anon\\(\\)`", all = FALSE)
  unlink(r$value)
  expect_error(suppressWarnings(dcm_anon(dcm(), mod_tags = "X")), "named by tag")
  expect_error(suppressWarnings(dcm_anon(dcm(), new_date = "yesterday")), "single date")
  expect_error(suppressWarnings(dcm_anon(dcm(), new_uids = "yes")), "TRUE")
})

test_that("dcm_subtract_date(base_date, origin) becomes shift_days", {
  local_dep_warnings()
  src <- dcm()
  study <- as.Date(dicom_tag_value(src, "StudyDate"), "%Y%m%d")
  r <- with_warnings(
    dcm_subtract_date(src, base_date = "2000-01-01", origin = as.Date("2010-01-01"))
  )
  out <- r$value
  on.exit(unlink(out), add = TRUE)
  expect_match(r$warnings, "`base_date` argument of `dcm_subtract_date\\(\\)`", all = FALSE)
  expect_match(r$warnings, "`origin` argument of `dcm_subtract_date\\(\\)`", all = FALSE)
  expected <- format(study - as.Date("2000-01-01") + as.Date("2010-01-01"), "%Y%m%d")
  expect_equal(unname(dicom_tag_value(out, "StudyDate")), expected)

  # Old positional form dcm_subtract_date(file, base_date); origin defaults to 1900-01-01
  withr::local_options(lifecycle_verbosity = "quiet")
  out2 <- dcm_subtract_date(src, study)
  on.exit(unlink(out2), add = TRUE)
  expect_equal(unname(dicom_tag_value(out2, "StudyDate")), "19000101")

  expect_error(dcm_subtract_date(src, base_date = study, shift_days = 3L), "not both")
  expect_error(dcm_subtract_date(src, origin = study), "only used together")
})

test_that("dcm_subtract_date(date_tags) is an error", {
  local_dep_warnings()
  lifecycle::expect_defunct(
    dcm_subtract_date(dcm(), base_date = "20000101", date_tags = "(0008,0020)")
  )
})

test_that("wide_hdr(keep_tags) filters with normalised tags", {
  local_dep_warnings()
  hdr <- read_dicom_header(dcm())
  w <- NULL
  lifecycle::expect_deprecated(w <- wide_hdr(hdr, keep_tags = c("(0010,0010)", "0008,0020")))
  expect_setequal(setdiff(names(w), "file"), c("PatientName", "StudyDate"))
  withr::local_options(lifecycle_verbosity = "quiet")
  w2 <- wide_hdr(dcm(), keep_tags = "PatientName")
  expect_equal(setdiff(names(w2), "file"), "PatientName")
})

test_that("read_dicom_header(path, file glob) searches the directory", {
  local_dep_warnings()
  dir <- withr::local_tempdir()
  file.copy(dcm(), file.path(dir, "a.dcm"))
  dir.create(file.path(dir, "sub"))
  file.copy(dcm(), file.path(dir, "sub", "b.dcm"))

  h <- NULL
  lifecycle::expect_deprecated(h <- read_dicom_header(path = dir), "file")
  expect_equal(unique(basename(h$file)), "a.dcm")
  withr::local_options(lifecycle_verbosity = "quiet")
  h2 <- read_dicom_header(path = dir, recursive = TRUE)
  expect_setequal(unique(basename(h2$file)), c("a.dcm", "b.dcm"))
  expect_error(read_dicom_header("*.nope", path = dir), "No files")
})

test_that("read_dicom_header() expands glob patterns in file with a warning", {
  local_dep_warnings()
  dir <- withr::local_tempdir()
  file.copy(dcm(), file.path(dir, "a.dcm"))
  h <- NULL
  lifecycle::expect_deprecated(h <- read_dicom_header(file.path(dir, "*.dcm")), "glob")
  expect_equal(unique(basename(h$file)), "a.dcm")
})

test_that("read_dicom_header(fail_on_nonzero_exit) warns and is ignored", {
  local_dep_warnings()
  lifecycle::expect_deprecated(read_dicom_header(dcm(), fail_on_nonzero_exit = TRUE))
})

test_that("current-style calls emit no deprecation warnings", {
  withr::local_options(lifecycle_verbosity = "warning")
  out <- tempfile(fileext = ".xml")
  on.exit(unlink(out))
  expect_no_warning(dcm2xml(dcm(), out_path = out))
  expect_no_warning(read_dicom_header(dcm()))
  expect_no_warning(wide_hdr(read_dicom_header(dcm())))
  rle <- NULL
  expect_no_warning(rle <- dcmcrle(dcm()))
  unlink(rle)
})
