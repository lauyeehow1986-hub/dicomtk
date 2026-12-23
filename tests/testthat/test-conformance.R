# Conformance assessment against third-party reference files.
#
# The files are downloaded (not bundled) by `Rscript tools/download_fixtures.R`
# into the user cache; every test skips when its file is absent, so this suite
# is a no-op on CRAN. Expected values come from pydicom/highdicom and are
# regenerated with `python3 tools/make_conformance_expected.py`.

conformance_expected <- function() {
  path <- test_path("fixtures", "conformance_expected.json")
  jsonlite::fromJSON(path, simplifyVector = FALSE)$files
}

conf_file <- function(id) {
  f <- dicomtk_conformance_file(id)
  if (is.null(f)) {
    skip(paste0("conformance file '", id, "' not cached; run tools/download_fixtures.R"))
  }
  f
}

expect_frame_matches <- function(pix, ref, label) {
  a <- as.numeric(pix)
  expect_equal(prod(dim(pix) %||% length(a)), prod(unlist(ref$shape)), label = paste(label, "size"))
  expect_equal(sum(a), ref$sum, label = paste(label, "sum"))
  expect_equal(sum(a^2), ref$sumsq, label = paste(label, "sum of squares"))
  expect_equal(range(a), c(ref$min, ref$max), label = paste(label, "range"))
}

ex <- conformance_expected()

native_ids <- c(
  "chr_h31", "chr_i2", "chr_x2", "color_pl", "image_dfl", "liver_1frame",
  "mlut_18", "mr_overlays", "rgb_32bit_2frame", "rgb_expb_32bit_2frame",
  "rtdose", "seg_binary_overlap", "seg_fractional", "sm_image", "vlut_04",
  "ybr_full_422", "examples_palette"
)

compressed_ids <- c(
  "jpeg_rgb_dcmtk", "jpegls_lossless", "jpegls_near_lossless", "jlsl_16_15",
  "j2k", "j2k_lossless", "htj2k_lossless_rgb"
)

test_that("every conformance header parses", {
  skip_if(is.null(dicomtk_conformance_file("rtstruct")), "conformance files not cached")
  for (id in names(ex)) {
    f <- dicomtk_conformance_file(id)
    if (is.null(f)) next
    hdr <- read_dicom_header(f)
    expect_s3_class(hdr, "tbl_df")
    expect_gt(nrow(hdr), 5, label = id)
  }
})

test_that("Patient Name decodes like pydicom across character sets", {
  ids <- c("chr_h31", "chr_i2", "chr_x2", "image_dfl", "rtstruct", "test_sr")
  for (id in ids) {
    f <- conf_file(id)
    hdr <- read_dicom_header(f)
    pn <- hdr$value[hdr$tag == "(0010,0010)"][1]
    # pydicom drops a trailing empty PN component group ("...=")
    expect_equal(sub("=+$", "", pn), ex[[id]]$patient_name, label = id)
  }
})

for (id in native_ids) {
  local({
    id <- id
    test_that(paste("native pixels match pydicom:", id), {
      f <- conf_file(id)
      e <- ex[[id]]
      pix <- read_dicom_pixels(f, frame = 1L, rescale = FALSE)
      ref <- if (!is.null(e$frame1_rgb)) e$frame1_rgb else e$frame1
      expect_frame_matches(pix, ref, id)
    })
  })
}

test_that("PALETTE COLOR indices are available with as_rgb = FALSE", {
  f <- conf_file("examples_palette")
  pix <- read_dicom_pixels(f, frame = 1L, rescale = FALSE, as_rgb = FALSE)
  expect_frame_matches(pix, ex$examples_palette$frame1, "palette indices")
})

for (id in compressed_ids) {
  local({
    id <- id
    test_that(paste("compressed pixels:", id), {
      f <- conf_file(id)
      e <- ex[[id]]
      expect_error(
        read_dicom_pixels(f, frame = 1L, rescale = FALSE),
        "dicom_decompress"
      )
      out <- withr::local_tempfile(fileext = ".dcm")
      ok <- tryCatch({
        dicom_decompress(f, out)
        TRUE
      }, error = function(err) FALSE)
      if (!ok) {
        codec <- dicomtk_codec_for_ts(e$transfer_syntax)
        msg <- paste("no decoder available for", e$transfer_syntax)
        if (is.na(codec)) skip(msg) else skip_codec_unless_required(codec, msg)
      }
      pix <- read_dicom_pixels(out, frame = 1L, rescale = FALSE)
      ref <- e$frame1
      if (grepl("^1\\.2\\.840\\.10008\\.1\\.2\\.4\\.(50|51|81|91|203)$", e$transfer_syntax)) {
        # lossy: decoders may differ by a few grey levels
        expect_equal(dim(pix)[seq_along(ref$shape)], unlist(ref$shape))
        expect_equal(mean(as.numeric(pix)), ref$sum / prod(unlist(ref$shape)), tolerance = 0.02)
      } else {
        expect_frame_matches(pix, ref, id)
      }
    })
  })
}

test_that("RT Structure Set exposes ROI names", {
  rt <- read_dicom_rt(conf_file("rtstruct"))
  expect_equal(rt$modality, "RTSTRUCT")
  names_found <- rt$rt_elements$value[rt$rt_elements$tag == "(3006,0026)"]
  expect_setequal(names_found, unlist(ex$rtstruct$roi_names))
})

test_that("RT Dose grid matches pydicom", {
  rt <- read_dicom_rt(conf_file("rtdose"))
  expect_equal(rt$modality, "RTDOSE")
  expect_equal(dim(rt$dose_grid), c(10L, 10L, ex$rtdose$frames))
})

test_that("RT Plan is recognised", {
  rt <- read_dicom_rt(conf_file("rtplan"))
  expect_equal(rt$modality, "RTPLAN")
  expect_gt(nrow(rt$rt_elements), 0)
})

test_that("SEG readers recover masks and labels", {
  for (id in c("seg_binary_overlap", "seg_fractional", "liver_1frame")) {
    seg <- read_dicom_seg(conf_file(id))
    e <- ex[[id]]
    expect_equal(dim(seg$mask)[3], e$frames, label = id)
    labels <- seg$segments$value[seg$segments$tag == "(0062,0005)"]
    expect_setequal(labels, unlist(e$segment_labels))
  }
  seg <- read_dicom_seg(conf_file("liver_1frame"))
  expect_equal(sum(seg$mask), ex$liver_1frame$frame1$sum)
})

test_that("Structured Reports parse into content tibbles", {
  for (id in c("test_sr", "hd_sr_document")) {
    sr <- read_dicom_sr(conf_file(id))
    expect_s3_class(sr, "tbl_df")
    expect_gt(nrow(sr), 0)
  }
})

test_that("files without pixel data or with unusual sequences parse", {
  for (id in c("priv_sq", "nested_priv_sq", "un_sequence", "chr_sq_encoding",
               "explvr_bigend_nometa", "waveform_ecg", "sm_annotations")) {
    hdr <- read_dicom_header(conf_file(id))
    expect_gt(nrow(hdr), 3, label = id)
  }
})
