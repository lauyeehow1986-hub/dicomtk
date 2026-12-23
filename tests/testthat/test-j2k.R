# JPEG 2000 / HTJ2K decoding via the optional OpenJPEG build dependency.
#
# These tests report the build's capabilities unconditionally and exercise the
# decoder only when OpenJPEG is linked in. Set DICOMTK_REQUIRE_CODECS to turn
# "not built with OpenJPEG" from a skip into a failure (see
# helper-require-codecs.R) so CI jobs that install OpenJPEG cannot pass by
# silently skipping.

j2k_ts <- c("1.2.840.10008.1.2.4.90", "1.2.840.10008.1.2.4.91")
htj2k_ts <- c("1.2.840.10008.1.2.4.201", "1.2.840.10008.1.2.4.202",
              "1.2.840.10008.1.2.4.203")

test_that("the OpenJPEG build flags are self-consistent", {
  has_opj <- dicomtk:::cpp_has_openjpeg()
  has_ht <- dicomtk:::cpp_has_htj2k()
  ver <- dicomtk:::cpp_openjpeg_version()

  expect_type(has_opj, "logical")
  expect_type(has_ht, "logical")
  expect_type(ver, "character")

  # HTJ2K cannot be available without OpenJPEG itself.
  expect_false(has_ht && !has_opj)

  if (has_opj) {
    expect_true(nzchar(ver))
    # Reported version must agree with whether HTJ2K was enabled at build time.
    expect_equal(has_ht, package_version(ver) >= package_version("2.5.0"))
  } else {
    expect_identical(ver, "")
  }
})

test_that("dicom_codecs() and dicom_capabilities() agree about J2K", {
  cod <- dicom_codecs()
  caps <- dicom_capabilities()
  has_opj <- dicomtk:::cpp_has_openjpeg()
  has_ht <- dicomtk:::cpp_has_htj2k()

  expect_true(all(j2k_ts %in% cod$transfer_syntax))
  expect_true(all(htj2k_ts %in% cod$transfer_syntax))

  # OpenJPEG is a native decoder, never a DCMTK one.
  expect_equal(cod$native[cod$transfer_syntax %in% j2k_ts], rep(has_opj, 2))
  expect_equal(cod$native[cod$transfer_syntax %in% htj2k_ts], rep(has_ht, 3))
  expect_false(any(cod$library[cod$transfer_syntax %in% c(j2k_ts, htj2k_ts)]))

  if (has_opj) expect_true(unname(caps["jpeg2000"]))
  if (has_ht) expect_true(unname(caps["htj2k"]))
})

test_that("dicom_info() reports the OpenJPEG version", {
  info <- dicom_info()
  expect_true(all(c("openjpeg_version", "htj2k") %in% names(info)))
  if (dicomtk:::cpp_has_openjpeg()) {
    expect_false(is.na(info$openjpeg_version))
  } else {
    expect_true(is.na(info$openjpeg_version))
  }
})

test_that("a build without OpenJPEG explains how to get JPEG 2000", {
  skip_if(dicomtk:::cpp_has_openjpeg(), "OpenJPEG is linked in")
  f <- dicomtk_conformance_file("j2k_lossless")
  skip_if(is.null(f), "conformance file not cached")
  # No DCMTK command-line tool decodes J2K either, so the message must point
  # at OpenJPEG rather than at DCMTK.
  expect_error(dicom_decompress(f, tempfile(fileext = ".dcm")), "OpenJPEG")
})

# ---- decoding --------------------------------------------------------------

j2k_cases <- list(
  list(id = "j2k_lossless", ts = "1.2.840.10008.1.2.4.90", ht = FALSE, lossy = FALSE),
  list(id = "j2k",          ts = "1.2.840.10008.1.2.4.91", ht = FALSE, lossy = TRUE),
  list(id = "htj2k_lossless_rgb", ts = "1.2.840.10008.1.2.4.201", ht = TRUE, lossy = FALSE)
)

for (case in j2k_cases) {
  local({
    case <- case
    test_that(paste("OpenJPEG decodes", case$id), {
      require_codec(if (case$ht) "htj2k" else "jpeg2000")
      skip_if_not(dicomtk:::cpp_has_openjpeg(), "built without OpenJPEG")
      if (case$ht) skip_if_not(dicomtk:::cpp_has_htj2k(), "OpenJPEG < 2.5.0: no HTJ2K")
      f <- dicomtk_conformance_file(case$id)
      skip_if(is.null(f), paste("conformance file", case$id, "not cached"))

      expect_equal(dicomtk:::dicom_transfer_syntax_of(f), case$ts)

      out <- withr::local_tempfile(fileext = ".dcm")
      dicom_decompress(f, out)

      # Decompression must land on Explicit VR Little Endian, uncompressed.
      expect_equal(dicomtk:::dicom_transfer_syntax_of(out), "1.2.840.10008.1.2.1")

      e <- jsonlite::fromJSON(
        test_path("fixtures", "conformance_expected.json"),
        simplifyVector = FALSE
      )$files[[case$id]]
      ref <- e$frame1
      pix <- read_dicom_pixels(out, frame = 1L, rescale = FALSE)
      a <- as.numeric(pix)

      expect_equal(dim(pix)[seq_along(ref$shape)], unlist(ref$shape))
      if (case$lossy) {
        expect_equal(mean(a), ref$sum / prod(unlist(ref$shape)), tolerance = 0.02)
      } else {
        expect_equal(sum(a), ref$sum)
        expect_equal(sum(a^2), ref$sumsq)
        expect_equal(range(a), c(ref$min, ref$max))
      }
    })
  })
}

test_that("decompressing JPEG 2000 twice is idempotent", {
  require_codec("jpeg2000")
  skip_if_not(dicomtk:::cpp_has_openjpeg(), "built without OpenJPEG")
  f <- dicomtk_conformance_file("j2k_lossless")
  skip_if(is.null(f), "conformance file not cached")

  once <- withr::local_tempfile(fileext = ".dcm")
  twice <- withr::local_tempfile(fileext = ".dcm")
  dicom_decompress(f, once)
  dicom_decompress(once, twice)
  expect_equal(
    as.numeric(read_dicom_pixels(twice, rescale = FALSE)),
    as.numeric(read_dicom_pixels(once, rescale = FALSE))
  )
})

test_that("HTJ2K RGB decompresses to interleaved RGB", {
  require_codec("htj2k")
  skip_if_not(dicomtk:::cpp_has_htj2k(), "built without HTJ2K support")
  f <- dicomtk_conformance_file("htj2k_lossless_rgb")
  skip_if(is.null(f), "conformance file not cached")

  out <- withr::local_tempfile(fileext = ".dcm")
  dicom_decompress(f, out)
  hdr <- read_dicom_header(out)
  tag <- function(t) hdr$value[hdr$tag == t][1]

  expect_equal(trimws(tag("(0028,0002)")), "3")
  # Samples are written pixel-interleaved regardless of the source layout.
  expect_equal(trimws(tag("(0028,0006)")), "0")
  # MCT is undone during decoding, so YBR_* becomes RGB; this file is already
  # RGB and must stay that way.
  expect_equal(trimws(tag("(0028,0004)")), "RGB")

  pix <- read_dicom_pixels(out, frame = 1L, rescale = FALSE)
  expect_equal(length(dim(pix)), 3L)
  expect_equal(dim(pix)[3], 3L)
})

test_that("a corrupt JPEG 2000 codestream fails cleanly", {
  skip_if_not(dicomtk:::cpp_has_openjpeg(), "built without OpenJPEG")
  f <- dicomtk_conformance_file("j2k_lossless")
  skip_if(is.null(f), "conformance file not cached")

  # Truncating the file leaves the encapsulated fragment unusable; the decoder
  # must raise an R condition rather than crash the session.
  raw_bytes <- readBin(f, "raw", file.size(f))
  bad <- withr::local_tempfile(fileext = ".dcm")
  writeBin(raw_bytes[seq_len(as.integer(length(raw_bytes) * 0.6))], bad)
  expect_error(dicom_decompress(bad, withr::local_tempfile(fileext = ".dcm")))
})

# ---- compression -----------------------------------------------------------

# OpenJPEG encodes JPEG 2000 Part 1 but not HTJ2K, so dicom_compress() offers
# "j2k" (.4.90, reversible 5/3) and "j2k_lossy" (.4.91, irreversible 9/7).

j2k_fixture <- function(name) {
  p <- system.file("extdata", "fixtures", name, package = "dicomtk")
  if (!nzchar(p)) skip(paste("fixture", name, "not installed"))
  p
}

# A real, downloaded CT slice; synthetic noise fixtures do not compress.
j2k_real_image <- function() {
  p <- file.path(dicomtk_fixture_dir(), "ct_pydicom_small", "CT_small.dcm")
  if (file.exists(p)) p else NULL
}

test_that("dicom_compress() rejects an unknown method", {
  f <- j2k_fixture("mono16_bits12.dcm")
  expect_error(dicom_compress(f, tempfile(fileext = ".dcm"), method = "htj2k"))
})

test_that("dicom_compress() explains itself when OpenJPEG is absent", {
  skip_if(dicomtk:::cpp_has_openjpeg(), "OpenJPEG is linked in")
  f <- j2k_fixture("mono16_bits12.dcm")
  expect_error(
    dicom_compress(f, tempfile(fileext = ".dcm"), method = "j2k"),
    "OpenJPEG"
  )
})

for (fx in c("mono16_bits12.dcm", "rgb8_planar0.dcm", "rgb8_planar1.dcm")) {
  local({
    fx <- fx
    test_that(paste("lossless JPEG 2000 round-trips exactly:", fx), {
      require_codec("jpeg2000")
      skip_if_not(dicomtk:::cpp_has_openjpeg(), "built without OpenJPEG")
      src <- j2k_fixture(fx)

      enc <- withr::local_tempfile(fileext = ".dcm")
      dec <- withr::local_tempfile(fileext = ".dcm")
      dicom_compress(src, enc, method = "j2k")

      expect_equal(dicomtk:::dicom_transfer_syntax_of(enc),
                   "1.2.840.10008.1.2.4.90")
      # Encapsulated pixel data still needs decompressing before reading.
      expect_error(read_dicom_pixels(enc, rescale = FALSE), "dicom_decompress")

      dicom_decompress(enc, dec)
      expect_equal(
        as.numeric(read_dicom_pixels(dec, rescale = FALSE)),
        as.numeric(read_dicom_pixels(src, rescale = FALSE))
      )
    })
  })
}

test_that("RGB is carried as YBR_RCT/YBR_ICT and comes back as RGB", {
  require_codec("jpeg2000")
  skip_if_not(dicomtk:::cpp_has_openjpeg(), "built without OpenJPEG")
  src <- j2k_fixture("rgb8_planar1.dcm")
  pi_of <- function(p) {
    h <- read_dicom_header(p)
    trimws(h$value[h$tag == "(0028,0004)"][1])
  }

  for (spec in list(c("j2k", "YBR_RCT"), c("j2k_lossy", "YBR_ICT"))) {
    enc <- withr::local_tempfile(fileext = ".dcm")
    dec <- withr::local_tempfile(fileext = ".dcm")
    dicom_compress(src, enc, method = spec[1], ratio = 4)
    # PS3.5 A.4.4: the MCT changes the photometric interpretation...
    expect_equal(pi_of(enc), spec[2])
    h <- read_dicom_header(enc)
    expect_equal(trimws(h$value[h$tag == "(0028,0006)"][1]), "0")
    # ...and decoding undoes it.
    dicom_decompress(enc, dec)
    expect_equal(pi_of(dec), "RGB")
  }
})

test_that("lossy JPEG 2000 shrinks the file and declares itself", {
  require_codec("jpeg2000")
  skip_if_not(dicomtk:::cpp_has_openjpeg(), "built without OpenJPEG")
  # A real image, not synthetic noise, so compression actually bites.
  src <- j2k_real_image()
  skip_if(is.null(src), "CT fixture not cached")

  enc <- withr::local_tempfile(fileext = ".dcm")
  dec <- withr::local_tempfile(fileext = ".dcm")
  dicom_compress(src, enc, method = "j2k_lossy", ratio = 10)

  expect_equal(dicomtk:::dicom_transfer_syntax_of(enc), "1.2.840.10008.1.2.4.91")
  expect_lt(file.size(enc), file.size(src))

  h <- read_dicom_header(enc)
  tag <- function(t) trimws(h$value[h$tag == t][1])
  expect_equal(tag("(0028,2110)"), "01")          # LossyImageCompression
  expect_equal(tag("(0028,2112)"), "10")          # ratio actually requested
  expect_equal(tag("(0028,2114)"), "ISO_15444_1") # method

  dicom_decompress(enc, dec)
  a <- as.numeric(read_dicom_pixels(src, rescale = FALSE))
  b <- as.numeric(read_dicom_pixels(dec, rescale = FALSE))
  expect_equal(length(a), length(b))
  # Lossy, but it must still be the same picture.
  expect_lt(mean(abs(a - b)), 0.02 * diff(range(a)))
})

test_that("lossless JPEG 2000 compresses a real image", {
  require_codec("jpeg2000")
  skip_if_not(dicomtk:::cpp_has_openjpeg(), "built without OpenJPEG")
  src <- j2k_real_image()
  skip_if(is.null(src), "CT fixture not cached")

  enc <- withr::local_tempfile(fileext = ".dcm")
  dec <- withr::local_tempfile(fileext = ".dcm")
  dicom_compress(src, enc, method = "j2k")
  expect_lt(file.size(enc), file.size(src))
  dicom_decompress(enc, dec)
  expect_equal(
    as.numeric(read_dicom_pixels(dec, rescale = FALSE)),
    as.numeric(read_dicom_pixels(src, rescale = FALSE))
  )
})

test_that("dicom_compress() refuses input it cannot encode", {
  require_codec("jpeg2000")
  skip_if_not(dicomtk:::cpp_has_openjpeg(), "built without OpenJPEG")

  # 32 bits per sample is beyond what OpenJPEG encodes.
  wide <- j2k_fixture("mono32_signed.dcm")
  expect_error(dicom_compress(wide, tempfile(fileext = ".dcm"), method = "j2k"),
               "31 bits")

  # Already-encapsulated input must be decompressed first.
  src <- j2k_fixture("mono16_bits12.dcm")
  rle <- withr::local_tempfile(fileext = ".dcm")
  dicom_compress(src, rle, method = "rle")
  expect_error(dicom_compress(rle, tempfile(fileext = ".dcm"), method = "j2k"),
               "decompress")

  # A nonsensical ratio is caught before any work happens.
  expect_error(
    dicom_compress(src, tempfile(fileext = ".dcm"), method = "j2k_lossy", ratio = 0.5),
    "greater than 1"
  )
})
