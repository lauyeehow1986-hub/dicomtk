# Encodings that are generated at test time with the DCMTK / GDCM command-line
# tools, so no compressed or third-party data has to be bundled. Each test
# skips when the tool it needs is not installed.

gen_tool <- function(name) {
  bin <- Sys.which(name)
  if (!nzchar(bin)) skip(paste(name, "is not installed"))
  unname(bin)
}

run_tool <- function(bin, args) {
  out <- suppressWarnings(system2(bin, args, stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status") %||% 0L
  if (!identical(as.integer(status), 0L)) {
    skip(paste(basename(bin), "failed:", paste(utils::tail(out, 2), collapse = " ")))
  }
  invisible(out)
}

fixture <- function(name) {
  system.file("extdata", "fixtures", name, package = "dicomtk", mustWork = TRUE)
}

transfer_syntax <- function(path) {
  hdr <- read_dicom_header(path)
  hdr$value[hdr$tag == "(0002,0010)"][1]
}

# Encode `src` with a command-line tool, then decode with dicomtk and compare
# to the uncompressed pixels.
check_codec <- function(tool, flags, src, ts, lossy = FALSE) {
  bin <- gen_tool(tool)
  enc <- withr::local_tempfile(fileext = ".dcm", .local_envir = parent.frame())
  dec <- withr::local_tempfile(fileext = ".dcm", .local_envir = parent.frame())
  run_tool(bin, c(flags, shQuote(src), shQuote(enc)))
  if (!file.exists(enc)) skip(paste(tool, "wrote no output"))
  expect_equal(transfer_syntax(enc), ts)
  expect_error(read_dicom_pixels(enc, rescale = FALSE), "dicom_decompress")

  ok <- tryCatch({
    dicom_decompress(enc, dec)
    TRUE
  }, error = function(err) FALSE)
  if (!ok) {
    codec <- dicomtk_codec_for_ts(ts)
    msg <- paste("no decoder available for", ts)
    if (is.na(codec)) skip(msg) else skip_codec_unless_required(codec, msg)
  }

  ref <- read_dicom_pixels(src, rescale = FALSE)
  got <- read_dicom_pixels(dec, rescale = FALSE)
  expect_equal(dim(got), dim(ref))
  if (lossy) {
    # lossy: mean error within 2% of the stored range
    span <- diff(range(as.numeric(ref)))
    expect_lt(mean(abs(as.numeric(got) - as.numeric(ref))), 0.02 * span)
  } else {
    expect_equal(as.numeric(got), as.numeric(ref))
  }
}

test_that("JPEG Baseline (1.2.840.10008.1.2.4.50)", {
  check_codec("dcmcjpeg", "+eb", fixture("rgb8_planar0.dcm"),
              "1.2.840.10008.1.2.4.50", lossy = TRUE)
})

test_that("JPEG Extended (1.2.840.10008.1.2.4.51)", {
  check_codec("dcmcjpeg", "+ee", fixture("mono16_bits12.dcm"),
              "1.2.840.10008.1.2.4.51", lossy = TRUE)
})

test_that("JPEG Lossless (1.2.840.10008.1.2.4.57)", {
  check_codec("dcmcjpeg", "+el", fixture("mono16_bits12.dcm"),
              "1.2.840.10008.1.2.4.57")
})

test_that("JPEG Lossless SV1 (1.2.840.10008.1.2.4.70)", {
  check_codec("dcmcjpeg", "+e1", fixture("mono16_bits12.dcm"),
              "1.2.840.10008.1.2.4.70")
})

test_that("JPEG-LS Lossless (1.2.840.10008.1.2.4.80)", {
  check_codec("dcmcjpls", "+el", fixture("mono16_bits12.dcm"),
              "1.2.840.10008.1.2.4.80")
})

test_that("JPEG-LS Near-Lossless (1.2.840.10008.1.2.4.81)", {
  check_codec("dcmcjpls", "+en", fixture("mono16_bits12.dcm"),
              "1.2.840.10008.1.2.4.81", lossy = TRUE)
})

test_that("JPEG 2000 Lossless (1.2.840.10008.1.2.4.90)", {
  check_codec("gdcmconv", "--j2k", fixture("ct32_explicit_le.dcm"),
              "1.2.840.10008.1.2.4.90")
})

test_that("RLE written by DCMTK decodes natively (1.2.840.10008.1.2.5)", {
  bin <- gen_tool("dcmcrle")
  for (name in c("mono16_bits12.dcm", "rgb8_planar1.dcm", "mono32_signed.dcm")) {
    src <- fixture(name)
    enc <- withr::local_tempfile(fileext = ".dcm")
    run_tool(bin, c(shQuote(src), shQuote(enc)))
    expect_equal(transfer_syntax(enc), "1.2.840.10008.1.2.5")
    expect_equal(
      as.numeric(read_dicom_pixels(enc, rescale = FALSE)),
      as.numeric(read_dicom_pixels(src, rescale = FALSE)),
      label = name
    )
  }
})

test_that("DICOMDIR media directories parse", {
  bin <- gen_tool("dcmmkdir")
  dir <- withr::local_tempdir()
  file.copy(fixture("ct32_explicit_le.dcm"), file.path(dir, "IMG00001"))
  file.copy(fixture("seg_binary_31x30.dcm"), file.path(dir, "IMG00002"))
  dicomdir <- file.path(dir, "DICOMDIR")
  run_tool(bin, c("+I", "+id", shQuote(dir), "+D", shQuote(dicomdir),
                  "IMG00001", "IMG00002"))
  hdr <- read_dicom(dicomdir, include_sequences = TRUE)
  expect_equal(hdr$value[hdr$tag == "(0002,0002)"][1], "1.2.840.10008.1.3.10")
  files <- hdr$value[hdr$tag == "(0004,1500)"]
  expect_setequal(trimws(files), c("IMG00001", "IMG00002"))
})

test_that("Encapsulated PDF round-trips through dcm2pdf()", {
  bin <- gen_tool("pdf2dcm")
  pdf_in <- withr::local_tempfile(fileext = ".pdf")
  grDevices::pdf(pdf_in)
  graphics::plot(1:3)
  grDevices::dev.off()
  dcm <- withr::local_tempfile(fileext = ".dcm")
  run_tool(bin, c(shQuote(pdf_in), shQuote(dcm)))
  pdf_out <- dcm2pdf(dcm, withr::local_tempfile(fileext = ".pdf"))
  a <- readBin(pdf_in, "raw", file.size(pdf_in))
  b <- readBin(pdf_out, "raw", file.size(pdf_out))
  # odd-length documents are padded with one byte in the DICOM encoding
  expect_equal(b[seq_along(a)], a)
  expect_lte(length(b) - length(a), 1L)
})

test_that("Grayscale Softcopy Presentation States from dcmpsmk parse", {
  bin <- gen_tool("dcmpsmk")
  gsps <- withr::local_tempfile(fileext = ".dcm")
  run_tool(bin, c(shQuote(fixture("ct32_explicit_le.dcm")), shQuote(gsps)))
  ps <- read_dicom_pstate(gsps)
  expect_s3_class(ps, "dicom_pstate")
  expect_equal(ps$header$value[ps$header$tag == "(0008,0060)"][1], "PR")
  expect_no_error(read_dicom_gsps(gsps))
})
