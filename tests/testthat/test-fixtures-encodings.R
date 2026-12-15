# Transfer syntax, byte order and character set conformance, checked against
# values decoded by pydicom (see tools/make_fixtures.py).

fixture <- function(name) {
  path <- system.file("extdata", "fixtures", name, package = "dicomtk")
  if (!nzchar(path)) testthat::skip(paste("fixture not installed:", name))
  path
}

expected <- function() {
  jsonlite::fromJSON(fixture("expected.json"), simplifyVector = TRUE)
}

pixel_fixtures <- c(
  "ct32_explicit_le.dcm", "ct32_implicit_le.dcm", "ct32_big_endian.dcm",
  "ct32_deflate.dcm", "ct32_no_meta_implicit.dcm", "ct32_no_meta_explicit.dcm",
  "ct32_no_meta_big_endian.dcm", "mono32_le.dcm", "mono32_big_endian.dcm"
)

test_that("every transfer syntax / byte order fixture decodes like pydicom", {
  exp <- expected()
  for (nm in pixel_fixtures) {
    f <- fixture(nm)
    expect_true(is_dicom(f), info = nm)
    px <- read_dicom_pixels(f, rescale = FALSE)
    expect_equal(dim(px), as.integer(exp[[nm]]$dim), info = nm)
    expect_equal(as.numeric(px), as.numeric(exp[[nm]]$pixels), info = nm)
  }
})

# Public (even-group) elements: private tags have no VR in Implicit VR files,
# so their values cannot be decoded without the vendor's private dictionary.
public <- function(h) {
  h[h$group != "0002" & strtoi(h$group, 16L) %% 2L == 0L, c("tag", "value")]
}

test_that("headers of all encodings agree with the Explicit VR LE reference", {
  ref <- public(read_dicom_header(fixture("ct32_explicit_le.dcm")))
  for (nm in setdiff(grep("^ct32_", pixel_fixtures, value = TRUE), "ct32_explicit_le.dcm")) {
    h <- public(read_dicom_header(fixture(nm)))
    expect_equal(h$tag, ref$tag, info = nm)
    # Implicit VR "US or SS" (e.g. PixelPaddingValue) must follow PixelRepresentation.
    expect_equal(h$value, ref$value, info = nm)
  }
})

test_that("transfer syntax is reported for files with File Meta Information", {
  exp <- expected()
  for (nm in c("ct32_implicit_le.dcm", "ct32_big_endian.dcm", "ct32_deflate.dcm")) {
    expect_equal(
      unname(dicom_tag_value(fixture(nm), "TransferSyntaxUID")),
      exp[[nm]]$transfer_syntax,
      info = nm
    )
  }
})

test_that("re-writing Big Endian, Deflated and meta-less files preserves pixels and values", {
  exp <- expected()
  ref <- read_dicom_header(fixture("ct32_explicit_le.dcm"))
  ref <- public(ref[ref$keyword != "PatientID", ])
  for (nm in c("ct32_big_endian.dcm", "ct32_deflate.dcm", "ct32_implicit_le.dcm",
               "ct32_no_meta_big_endian.dcm", "mono32_big_endian.dcm")) {
    out <- tempfile(fileext = ".dcm")
    dicom_modify(fixture(nm), tags = list(PatientID = "REWRITTEN"), out_path = out)
    expect_equal(unname(dicom_tag_value(out, "TransferSyntaxUID")), "1.2.840.10008.1.2.1", info = nm)
    expect_equal(as.numeric(read_dicom_pixels(out, rescale = FALSE)),
                 as.numeric(exp[[nm]]$pixels), info = nm)
    if (startsWith(nm, "ct32_")) {
      h <- read_dicom_header(out)
      h <- public(h[h$keyword != "PatientID", ])
      expect_equal(h$value[match(ref$tag, h$tag)], ref$value, info = nm)
    }
    unlink(out)
  }
})

charset_fixtures <- c(
  "chr_latin1.dcm", "chr_german.dcm", "chr_cyrillic.dcm", "chr_greek.dcm",
  "chr_hebrew.dcm", "chr_arabic.dcm", "chr_utf8.dcm", "chr_gb18030.dcm",
  "chr_jis_x0208.dcm", "chr_jis_kana.dcm", "chr_korean.dcm",
  "chr_undeclared_latin1.dcm"
)

test_that("Specific Character Set values are decoded to UTF-8", {
  exp <- expected()
  for (nm in charset_fixtures) {
    f <- fixture(nm)
    pn <- unname(dicom_tag_value(f, "PatientName"))
    expect_equal(pn, exp[[nm]]$PatientName, info = nm)
    expect_true(Encoding(pn) %in% c("UTF-8", "unknown"), info = nm)
    hdr <- read_dicom_header(f)
    expect_equal(hdr$value[hdr$keyword == "PatientName"], exp[[nm]]$PatientName, info = nm)
    if (!is.null(exp[[nm]]$StudyDescription)) {
      expect_equal(unname(dicom_tag_value(f, "StudyDescription")),
                   exp[[nm]]$StudyDescription, info = nm)
    }
  }
})

test_that("a sequence item's own Specific Character Set applies only to that item", {
  exp <- expected()[["chr_sequence_override.dcm"]]
  hdr <- read_dicom(fixture("chr_sequence_override.dcm"), include_sequences = TRUE)
  pn <- hdr$value[hdr$keyword == "PatientName"]
  depth <- hdr$depth[hdr$keyword == "PatientName"]
  expect_equal(pn[depth == 0], exp$PatientName)
  expect_equal(pn[depth == 1], exp$ItemPatientName)
})

test_that("writing non-ASCII text declares ISO_IR 192 and round-trips", {
  exp <- expected()
  for (nm in c("chr_latin1.dcm", "chr_jis_kana.dcm", "chr_undeclared_latin1.dcm")) {
    out <- tempfile(fileext = ".dcm")
    dicom_modify(fixture(nm), tags = list(PatientID = "X"), out_path = out)
    expect_equal(unname(dicom_tag_value(out, "SpecificCharacterSet")), "ISO_IR 192", info = nm)
    expect_equal(unname(dicom_tag_value(out, "PatientName")), exp[[nm]]$PatientName, info = nm)
    raw <- readBin(out, "raw", file.size(out))
    utf8 <- charToRaw(enc2utf8(exp[[nm]]$PatientName))
    expect_true(length(grepRaw(utf8, raw, fixed = TRUE)) > 0, info = nm)
    unlink(out)
  }

  # Non-ASCII text added to a pure-ASCII file.
  out <- tempfile(fileext = ".dcm")
  on.exit(unlink(out))
  dicom_modify(fixture("ct32_explicit_le.dcm"), tags = list(PatientName = "Zoë^Anaïs"),
               out_path = out)
  expect_equal(unname(dicom_tag_value(out, "SpecificCharacterSet")), "ISO_IR 192")
  expect_equal(unname(dicom_tag_value(out, "PatientName")), "Zoë^Anaïs")
})

test_that("non-DICOM files are still rejected", {
  txt <- tempfile(fileext = ".txt")
  on.exit(unlink(txt))
  writeLines(c("not a dicom file", "at all"), txt)
  expect_false(is_dicom(txt))
  bin <- tempfile()
  writeBin(as.raw(c(0x08, 0x00, 0x05, 0x00, 0xff, 0xff, 0xff, 0x7f, 0, 0)), bin)
  expect_false(is_dicom(bin))
})
