# Regression tests for GitHub issues #2, #6, #8-#12 and #14-#22.

# --- #2: binary elements survive a rewrite -----------------------------------

last_bytes <- function(path, n) utils::tail(readBin(path, "raw", file.size(path)), n)

test_that("#2 a large private OB element is written back byte for byte", {
  f <- withr::local_tempfile(fileext = ".dcm")
  g <- withr::local_tempfile(fileext = ".dcm")
  blob <- as.raw(rep_len(0:255, 70000L))
  make_dcm(f, list(
    list(g = 0x0010, e = 0x0010, vr = "PN", value = "ORIG"),
    list(g = 0x0029, e = 0x0010, vr = "LO", value = "ACME"),
    list(g = 0x0029, e = 0x1020, vr = "OB", value = blob)
  ))
  dicom_modify(f, tags = list(PatientName = "X"), out_path = g)
  expect_identical(last_bytes(g, 70000L), blob)
})

test_that("#2 big-endian binary elements are kept and byte-swapped to little endian", {
  f <- withr::local_tempfile(fileext = ".dcm")
  g <- withr::local_tempfile(fileext = ".dcm")
  vals <- rep_len(0:999, 40000L)
  make_dcm(f, list(
    list(g = 0x0010, e = 0x0010, vr = "PN", value = "ORIG"),
    list(g = 0x0029, e = 0x0010, vr = "LO", value = "ACME"),
    list(g = 0x0029, e = 0x1020, vr = "OW",
         value = writeBin(vals, raw(), size = 2L, endian = "big"))
  ), ts = "1.2.840.10008.1.2.2")
  dicom_modify(f, tags = list(PatientName = "X"), out_path = g)
  expect_identical(last_bytes(g, 80000L), writeBin(vals, raw(), size = 2L, endian = "little"))
})

# --- #6: RLE with colour-by-plane input --------------------------------------

rgb_planes <- list(R = c(10, 20, 30, 40), G = c(50, 60, 70, 80), B = c(90, 100, 110, 120))

rgb_header <- function(planar) {
  us <- function(e, x) list(g = 0x0028, e = e, vr = "US", value = dcm_le16(x))
  list(us(0x0002, 3), list(g = 0x0028, e = 0x0004, vr = "CS", value = "RGB"),
       us(0x0006, planar), us(0x0010, 2), us(0x0011, 2), us(0x0100, 8),
       us(0x0101, 8), us(0x0102, 7), us(0x0103, 0))
}

native_rgb <- function(planar, path) {
  bytes <- if (planar == 1) unlist(rgb_planes) else as.vector(do.call(rbind, rgb_planes))
  make_dcm(path, c(rgb_header(planar), list(
    list(g = 0x7fe0, e = 0x0010, vr = "OB", value = as.raw(bytes)))))
}

rle_first_segment <- function(path) {
  b <- readBin(path, "raw", file.size(path))
  tag <- as.raw(c(0xfe, 0xff, 0x00, 0xe0))
  hits <- which(vapply(seq_len(length(b) - 3L),
                       function(i) identical(b[i + 0:3], tag), logical(1L)))
  frag <- b[(hits[2L] + 8L):length(b)]
  off <- readBin(frag[5:8], "integer", size = 4L, endian = "little")
  as.integer(frag[off + 2:5]) # literal run: 1 header byte, then 4 pixels
}

for (planar in 0:1) {
  test_that(paste0("#6 RLE compression stores one colour plane per segment (planar ", planar, ")"), {
    nat <- native_rgb(planar, withr::local_tempfile(fileext = ".dcm"))
    cmp <- dicom_compress(nat, method = "rle", out_path = withr::local_tempfile(fileext = ".dcm"))
    expect_identical(rle_first_segment(cmp), as.integer(rgb_planes$R))
    expect_equal(as.vector(read_dicom_pixels(cmp)), as.vector(read_dicom_pixels(nat)))
  })

  test_that(paste0("#6 a conformant RLE file decompresses to the right colours (planar ", planar, ")"), {
    seg <- function(x) as.raw(c(3, x, 128)) # literal run of 4 + no-op pad
    frag <- c(dcm_le32(3), dcm_le32(64), dcm_le32(70), dcm_le32(76), raw(48),
              seg(rgb_planes$R), seg(rgb_planes$G), seg(rgb_planes$B))
    item <- function(x) c(as.raw(c(0xfe, 0xff, 0x00, 0xe0)), dcm_le32(length(x)), x)
    rle <- make_dcm(withr::local_tempfile(fileext = ".dcm"), rgb_header(planar),
                    ts = "1.2.840.10008.1.2.5")
    con <- file(rle, "ab")
    writeBin(c(as.raw(c(0xe0, 0x7f, 0x10, 0x00)), charToRaw("OB"), raw(2L),
               as.raw(rep(0xff, 4)), item(raw(0)), item(frag),
               as.raw(c(0xfe, 0xff, 0xdd, 0xe0)), raw(4L)), con)
    close(con)
    nat <- native_rgb(planar, withr::local_tempfile(fileext = ".dcm"))
    dec <- dicom_decompress(rle, out_path = withr::local_tempfile(fileext = ".dcm"))
    expect_equal(as.vector(read_dicom_pixels(rle)), as.vector(read_dicom_pixels(nat)))
    expect_equal(as.vector(read_dicom_pixels(dec)), as.vector(read_dicom_pixels(nat)))
  })
}

# --- #8: SEG geometry --------------------------------------------------------

test_that("#8 dicom_seg() rejects a mask whose grid differs from the reference", {
  vol <- ref_volume(c(8L, 8L, 6L))
  expect_error(dicom_seg(array(0L, c(4L, 4L, 3L)), vol), "dimensions")
  expect_error(dicom_seg(array(0L, c(8L, 8L, 3L)), vol), "dimensions")
})

# A SEG file as another tool would write it: only some frames, with positions
write_sparse_seg <- function(path, masks, positions, segment_number = rep(1L, length(masks))) {
  base <- withr::local_tempfile(fileext = ".dcm")
  d <- dim(masks[[1L]])
  frames <- lapply(seq_along(masks), function(i) list(
    `(0020,9113)` = list(list(`(0020,0032)` = paste(positions[[i]], collapse = "\\"))),
    `(0062,000A)` = list(list(`(0062,000B)` = as.character(segment_number[i])))
  ))
  segments <- lapply(sort(unique(segment_number)), function(s) list(
    `(0062,0004)` = as.character(s), `(0062,0005)` = paste0("Seg", s)))
  dicomtk:::cpp_write_dicom_dataset(
    base,
    c("SOPClassUID", "Modality", "Rows", "Columns", "NumberOfFrames"),
    c("1.2.840.10008.5.1.4.1.1.66.4", "SEG", d[1L], d[2L], length(masks)),
    list(`(0062,0002)` = segments, `(5200,9230)` = frames)
  )
  bits <- unlist(lapply(masks, function(m) as.integer(t(m))))
  dicomtk:::cpp_write_dicom_raw_pixels(base, path, dicomtk:::cpp_pack_bits(bits),
                                       number_of_frames = length(masks))
  path
}

test_that("#8 read_dicom_seg() places frames on the slices their positions name", {
  vol <- ref_volume(c(8L, 8L, 6L))
  pos <- function(k) as.vector(voxel_to_world(vol, cbind(1, 1, k), index_base = 1L))
  m <- function(n) { x <- matrix(0L, 8L, 8L); x[seq_len(n)] <- 1L; x }

  f <- withr::local_tempfile(fileext = ".dcm")
  write_sparse_seg(f, list(m(5), m(3)), list(pos(6), pos(4)))
  back <- read_dicom_seg(f, ref_volume = vol)
  expect_equal(dim(back$array), c(8L, 8L, 6L))
  expect_equal(apply(back$array, 3L, sum), c(0, 0, 0, 3, 0, 5))

  # Two segments, interleaved
  write_sparse_seg(f, list(m(5), m(3), m(7)), list(pos(6), pos(4), pos(4)), c(1L, 1L, 2L))
  back <- read_dicom_seg(f, ref_volume = vol)
  expect_equal(dim(back$array), c(8L, 8L, 6L, 2L))
  expect_equal(apply(back$array, 3:4, sum),
               cbind(c(0, 0, 0, 3, 0, 5), c(0, 0, 0, 7, 0, 0)))
  expect_equal(back$segments$label, c("Seg1", "Seg2"))
})

test_that("#8 read_dicom_seg() refuses to guess where unmatched frames belong", {
  vol <- ref_volume(c(8L, 8L, 6L))
  f <- withr::local_tempfile(fileext = ".dcm")
  write_sparse_seg(f, list(matrix(1L, 8L, 8L)), list(c(0, 0, 9999)))
  expect_error(read_dicom_seg(f, ref_volume = vol), "position")
})

test_that("#8 write_dicom_seg() records where every frame and segment belongs", {
  vol <- ref_volume(c(8L, 10L, 3L))
  m4 <- array(0L, dim = c(8L, 10L, 3L, 2L))
  m4[2:4, 2:9, 3L, 1L] <- 1L
  m4[3:7, 5:6, 1:2, 2L] <- 1L # overlaps nothing, but exercises segment 2
  seg <- dicom_seg(m4, vol, tibble::tibble(segment_id = 1:2, label = c("Left", "Right")))
  f <- withr::local_tempfile(fileext = ".dcm")
  write_dicom_seg(seg, f)

  hdr <- read_dicom(f, include_sequences = TRUE)
  per_frame <- startsWith(hdr$sequence_path, "(5200,9230)")
  expect_equal(sum(per_frame & hdr$tag == "(0020,0032)"), 6L)
  expect_equal(sum(per_frame & hdr$tag == "(0062,000B)"), 6L)
  expect_setequal(hdr$value[per_frame & hdr$tag == "(0008,1155)"], vol$uids$sop_instance_uids)

  back <- read_dicom_seg(f, ref_volume = vol)
  expect_equal(back$array, m4)
  expect_equal(back$segments$label, c("Left", "Right"))
})

test_that("#8 a 3D label map keeps its segments apart in the SEG file", {
  vol <- ref_volume(c(8L, 8L, 3L))
  lab <- array(0L, dim = c(8L, 8L, 3L))
  lab[1:2, 1:2, 1L] <- 1L
  lab[5:7, 5:7, 2L] <- 2L
  seg <- dicom_seg(lab, vol, tibble::tibble(segment_id = 1:2, label = c("A", "B")))
  f <- withr::local_tempfile(fileext = ".dcm")
  write_dicom_seg(seg, f)
  expect_equal(as_labelmap(read_dicom_seg(f, ref_volume = vol))$array, lab)
})

# --- #9: RTSTRUCT files ------------------------------------------------------

write_square_rtstruct <- function(path, with_contours = TRUE) {
  sq <- rbind(c(-12, -12), c(-6, -12), c(-6, -6), c(-12, -6))
  contour <- dcm_item(list(
    list(g = 0x3006, e = 0x0042, vr = "CS", value = "CLOSED_PLANAR"),
    list(g = 0x3006, e = 0x0046, vr = "IS", value = "4"),
    list(g = 0x3006, e = 0x0050, vr = "DS", value = as.character(as.vector(t(cbind(sq, 2.5)))))
  ))
  roi_contour <- dcm_item(list(
    list(g = 0x3006, e = 0x002A, vr = "IS", value = c("0", "255", "0")),
    list(g = 0x3006, e = 0x0040, vr = "SQ", value = contour),
    list(g = 0x3006, e = 0x0084, vr = "IS", value = "7")
  ))
  roi_def <- dcm_item(list(
    list(g = 0x3006, e = 0x0022, vr = "IS", value = "7"),
    list(g = 0x3006, e = 0x0026, vr = "LO", value = "Square")
  ))
  els <- list(
    list(g = 0x0008, e = 0x0016, vr = "UI", value = "1.2.840.10008.5.1.4.1.1.481.3"),
    list(g = 0x0008, e = 0x0018, vr = "UI", value = "1.2.3.4.5.6.7"),
    list(g = 0x0008, e = 0x0060, vr = "CS", value = "RTSTRUCT"),
    list(g = 0x3006, e = 0x0020, vr = "SQ", value = roi_def)
  )
  if (with_contours) {
    els <- c(els, list(list(g = 0x3006, e = 0x0039, vr = "SQ", value = roi_contour)))
  }
  make_dcm(path, els)
}

test_that("#9 read_dicom_rt() returns the ROIs and contours of an RTSTRUCT file", {
  rt <- read_dicom_rt(write_square_rtstruct(withr::local_tempfile(fileext = ".dcm")))
  expect_equal(rt$rois$roi_number, 7L)
  expect_equal(rt$rois$roi_name, "Square")
  expect_equal(rt$rois$roi_color, "0\\255\\0")
  expect_equal(rt$contours$roi_number, 7L)
  expect_equal(rt$contours$geometric_type, "CLOSED_PLANAR")
  expect_equal(rt$contours$n_points, 4L)
  expect_equal(rt$contours$contour_data[[1L]],
               c(-12, -12, 2.5, -6, -12, 2.5, -6, -6, 2.5, -12, -6, 2.5))
})

test_that("#9 rtstruct_to_seg() rasterizes an RTSTRUCT file in the right place", {
  vol <- ref_volume(c(16L, 16L, 4L)) # origin (-16, -16, 0), 1 x 1 x 2.5 mm
  f <- write_square_rtstruct(withr::local_tempfile(fileext = ".dcm"))
  seg <- rtstruct_to_seg(f, vol)
  expected <- array(0L, dim = c(16L, 16L, 4L))
  expected[5:11, 5:11, 2L] <- 7L
  expect_equal(seg$array, expected)
  expect_equal(seg$segments$label, "Square")
})

test_that("#9 rtstruct_to_seg() warns when there is nothing to rasterize", {
  vol <- ref_volume(c(16L, 16L, 4L))
  f <- write_square_rtstruct(withr::local_tempfile(fileext = ".dcm"), with_contours = FALSE)
  expect_warning(rtstruct_to_seg(f, vol), "contour")
})

# --- #10: DVH from an RTDOSE path --------------------------------------------

write_column_dose <- function(path, offsets = "0\\2.5\\5\\7.5") {
  dose_gy <- array(rep(1:8, each = 8L), dim = c(8L, 8L, 4L)) # column j has j Gy
  tags <- c(
    Modality = "RTDOSE", SOPClassUID = "1.2.840.10008.5.1.4.1.1.481.2",
    NumberOfFrames = "4", PixelSpacing = "2.5\\2.5", SliceThickness = "2.5",
    ImagePositionPatient = "100\\100\\50", ImageOrientationPatient = "1\\0\\0\\0\\1\\0",
    "(3004,000C)" = offsets, "(3004,000E)" = "0.01",
    "(3004,0002)" = "GY", "(3004,0004)" = "PHYSICAL"
  )
  dicomtk:::cpp_write_dicom_multiframe(as.double(dose_gy * 100), dim(dose_gy), path,
                                       names(tags), unname(tags))
  path
}

test_that("#10 dicom_dvh() uses the geometry stored in the RTDOSE file", {
  f <- write_column_dose(withr::local_tempfile(fileext = ".dcm"))
  ref <- ref_volume(c(8L, 8L, 4L), spacing = c(2.5, 2.5, 2.5), origin = c(100, 100, 50))
  m <- array(0L, dim = dim(ref))
  m[, 2L, 2L] <- 1L
  met <- dicom_dvh(f, dicom_seg(m, ref))$metrics
  expect_equal(c(met$min_dose, met$mean_dose, met$max_dose), c(2, 2, 2))
})

test_that("#10 dicom_dvh() warns about, and leaves out, voxels outside the dose grid", {
  f <- write_column_dose(withr::local_tempfile(fileext = ".dcm"))
  # Same grid moved +10 mm along x: columns 5-8 fall outside the dose grid
  ref <- ref_volume(c(8L, 8L, 4L), spacing = c(2.5, 2.5, 2.5), origin = c(110, 100, 50))
  m <- array(0L, dim = dim(ref))
  m[1L, , 1L] <- 1L
  expect_warning(dvh <- dicom_dvh(f, dicom_seg(m, ref)), "outside the dose grid")
  expect_equal(dvh$metrics$min_dose, 5)
  expect_equal(dvh$metrics$mean_dose, 6.5)
  expect_equal(dvh$metrics$max_dose, 8)
})

# --- #11: per-slice MR scale factors -----------------------------------------

test_that("#11 dicom_mr_rescale() applies each slice's own scale factors", {
  d <- withr::local_tempdir()
  synth <- dicom_synthesize(out_dir = d, modality = "MR", dims = c(4L, 4L, 2L))
  files <- sort(synth$files)
  dicom_modify(files[1L], tags = list(RescaleSlope = "1", RescaleIntercept = "0",
                                      "(2005,100E)" = "1"))
  dicom_modify(files[2L], tags = list(RescaleSlope = "3", RescaleIntercept = "10",
                                      "(2005,100E)" = "4"))
  pv <- read_dicom_volume(d, rescale = FALSE, warn = FALSE)$voxels

  dv <- dicom_mr_rescale(d, philips_float = FALSE)$voxels
  expect_equal(dv[, , 1L], pv[, , 1L], ignore_attr = TRUE)
  expect_equal(dv[, , 2L], pv[, , 2L] * 3 + 10, ignore_attr = TRUE)

  fp <- dicom_mr_rescale(d, philips_float = TRUE)$voxels
  expect_equal(fp[, , 1L], pv[, , 1L], ignore_attr = TRUE)
  expect_equal(fp[, , 2L], (pv[, , 2L] * 3 + 10) / (3 * 4), ignore_attr = TRUE)

  # An already rescaled volume must not be rescaled twice
  vol <- read_dicom_volume(d, warn = FALSE)
  expect_equal(dicom_mr_rescale(vol, philips_float = FALSE)$voxels[, , 2L],
               pv[, , 2L] * 3 + 10, ignore_attr = TRUE)
})

# --- #12: three-slice stacks are not RGB -------------------------------------

test_that("#12 plot_dicom() honours `frame` for a 3-slice grayscale stack", {
  arr3 <- array(rep(c(0, 100, 200), each = 16L), dim = c(4L, 4L, 3L))
  shown <- vapply(1:3, function(k) {
    unique(plot_dicom(arr3, frame = k, window = c(100, 200))$data$intensity)
  }, numeric(1L))
  expect_equal(shown, c(0, 0.5, 1))
})

test_that("#12 plot_dicom() still blends a colour image to luminance", {
  arr <- array(rep(c(0, 100, 200), each = 16L), dim = c(4L, 4L, 3L))
  attr(arr, "photometric") <- "RGB"
  expect_equal(unique(plot_dicom(arr, window = c(100, 200))$data$intensity),
               0.587 * 0.5 + 0.114)
})

# --- #14: burned-in annotations ----------------------------------------------

test_that("#14 annotation coordinates are burned as (x, y) = (column, row)", {
  vol <- new_dicom_volume(array(0, dim = c(16L, 32L, 1L)))
  burned <- function(type, coords) {
    ann <- tibble::tibble(slice = 1L, graphic_type = type, coords = list(coords))
    res <- dicom_burn_annotations(vol, ann, withr::local_tempdir(), burn_value = 1)
    which(matrix(read_dicom_pixels(res$files[1L]), 16L, 32L) > 0, arr.ind = TRUE)
  }
  line <- burned("POLYLINE", c(2, 4, 30, 4))
  expect_equal(unique(line[, "row"]), 4L)
  expect_equal(sort(line[, "col"]), 2:30)

  pt <- burned("POINT", c(25, 6))
  expect_equal(c(range(pt[, "row"]), range(pt[, "col"])), c(5, 7, 24, 26))

  circ <- burned("CIRCLE", c(20, 8, 24, 8))
  expect_equal(c(range(circ[, "row"]), range(circ[, "col"])), c(4, 12, 16, 24))
})

test_that("#14 GSPS files keep the slice an annotation belongs to", {
  ann <- tibble::tibble(slice = c(3L, 2L), graphic_type = "POLYLINE",
                        coords = list(c(2, 4, 7, 4), c(1, 1, 5, 5)), text = c("a", "b"))
  pr <- withr::local_tempfile(fileext = ".dcm")

  # With a reference volume: by SOP Instance UID
  vol <- ref_volume(c(8L, 8L, 3L))
  write_dicom_gsps(ann, pr, ref_volume = vol)
  gs <- read_dicom_gsps(pr)
  uids <- vol$frame_meta$SOPInstanceUID
  expect_equal(gs$graphics$ref_sop_uid, uids[c(3L, 2L)])
  expect_equal(dicom_burn_annotations(vol, gs, withr::local_tempdir())$slices, 2:3)

  # Without one: by frame number
  write_dicom_gsps(ann, pr)
  gs <- read_dicom_gsps(pr)
  expect_equal(gs$graphics$slice, c(3L, 2L))
  plain <- new_dicom_volume(array(0, dim = c(8L, 8L, 3L)))
  expect_equal(dicom_burn_annotations(plain, gs, withr::local_tempdir())$slices, 2:3)
})

test_that("#14 a GSPS that refers to other images is not burned onto slice 1", {
  vol <- ref_volume(c(8L, 8L, 3L), seed = 1L)
  other <- ref_volume(c(8L, 8L, 3L), seed = 2L)
  ann <- tibble::tibble(slice = 2L, graphic_type = "POINT", coords = list(c(4, 4)))
  pr <- withr::local_tempfile(fileext = ".dcm")
  write_dicom_gsps(ann, pr, ref_volume = other)
  expect_error(dicom_burn_annotations(vol, read_dicom_gsps(pr), withr::local_tempdir()),
               "reference")
})

# --- #15 / #16: polygon rasterization ----------------------------------------

rect_xy <- function(x0, x1, y0, y1) {
  matrix(c(x0, y0, x1, y0, x1, y1, x0, y1), ncol = 2L, byrow = TRUE)
}

test_that("#15 WSI annotations land on row = y, column = x", {
  rois <- list(
    list(label = "A", type = "POLYGON", coords = rect_xy(20, 30, 2, 6)),
    list(label = "B", type = "POLYGON", coords = rect_xy(45, 60, 10, 20))
  )
  mask <- wsi_annotations_to_mask(dicom_wsi_annotations(rois, pixel_matrix_dims = c(32L, 64L)))
  expected <- matrix(0L, 32L, 64L)
  expected[2:6, 20:30] <- 1L
  expected[10:20, 45:60] <- 2L
  expect_equal(mask, expected)
})

test_that("#16 the rasterizer treats rows and columns alike", {
  m <- rasterize_polygon_2d(rect_xy(5, 15, 5, 15), 20L, 20L)
  expected <- matrix(FALSE, 20L, 20L)
  expected[5:15, 5:15] <- TRUE
  expect_equal(m, expected)

  # Off-grid vertices and slanted edges: transposing the polygon transposes the mask
  tri <- matrix(c(2.3, 3.1, 17.6, 6.4, 8.2, 18.9), ncol = 2L, byrow = TRUE)
  expect_equal(rasterize_polygon_2d(tri[, 2:1], 20L, 20L), t(rasterize_polygon_2d(tri, 20L, 20L)))
  half <- rect_xy(4.5, 9.5, 4.5, 9.5)
  expect_equal(sum(rasterize_polygon_2d(half, 20L, 20L)), 25L)
})

test_that("#16 a traced mask rasterizes back to itself", {
  m <- matrix(FALSE, 24L, 40L)
  m[5:12, 25:35] <- TRUE
  m[8:20, 30:33] <- TRUE
  poly <- trace_contours_2d(m)
  expect_equal(rasterize_polygons_2d(poly, 40L, 24L), m)
})

# --- #17: 4D multi-segment masks ---------------------------------------------

seg_4d <- function() {
  vol <- new_dicom_volume(array(100, dim = c(16L, 16L, 4L)), modality = "CT")
  m4 <- array(0L, dim = c(16L, 16L, 4L, 2L))
  m4[3:7, 3:7, 2L, 1L] <- 1L     # 25 voxels
  m4[10:12, 10:12, 2L, 2L] <- 1L # 9 voxels
  list(vol = vol, seg = dicom_seg(m4, vol, tibble::tibble(segment_id = 1:2,
                                                         label = c("Left", "Right"))))
}

test_that("#17 every consumer of a 4D mask measures each segment on its own", {
  x <- seg_4d()
  expect_equal(dicom_sr_tid1500(x$vol, x$seg)$summary$volume_mm3, c(25, 9))
  expect_equal(to_omop_image_feature(x$seg)$value_as_number, c(25, 9))
  expect_equal(dicom_dvh(x$vol, x$seg)$metrics$volume_cc, c(25, 9) / 1000)
  rt <- seg_to_rtstruct(x$seg, x$vol)
  expect_equal(rt$contours$roi_number, 1:2)
})

# --- #18: C-ECHO -------------------------------------------------------------

test_that("#18 dicom_echo() reports what the peer really answered", {
  skip_on_cran() # opens a local socket
  echo <- function(...) dicomtk:::cpp_dicom_echo_loopback_test("ORTHANC", "DICOMTK", ...)

  ok <- echo()
  expect_true(ok$success)

  rejected <- echo(pc_result = 4L)
  expect_false(rejected$success)
  expect_equal(rejected$status, "PRESENTATION_CONTEXT_REJECTED")

  failed <- echo(echo_status = 0x0122L)
  expect_false(failed$success)
  expect_equal(failed$status, "ECHO_FAILED")
  expect_match(failed$message, "0x0122")
})

# --- #19: FHIR UID identifiers -----------------------------------------------

test_that("#19 ImagingStudy identifiers use urn:oid", {
  ph <- dicom_synthesize(out_dir = withr::local_tempdir(), dims = c(8L, 8L, 2L))
  uid <- read_dicom(ph$out_dir, wide = TRUE)$StudyInstanceUID[1L]
  img <- as_fhir_imaging_study(ph$out_dir, patient_ref = "Patient/p1")
  expect_equal(img$identifier[[1L]]$system, "urn:dicom:uid")
  expect_equal(img$identifier[[1L]]$value, paste0("urn:oid:", uid))
})

test_that("#19 link_synthea_cohort() links standard and older identifiers", {
  ph <- dicom_synthesize(out_dir = withr::local_tempdir(), dims = c(8L, 8L, 2L))
  uid <- read_dicom(ph$out_dir, wide = TRUE)$StudyInstanceUID[1L]
  for (prefix in c("urn:oid:", "urn:dicom:uid:", "")) {
    dir <- withr::local_tempdir()
    jsonlite::write_json(list(resourceType = "Bundle", type = "collection", entry = list(
      list(resource = list(resourceType = "Patient", id = "p1", gender = "female",
                           birthDate = "1970-01-01",
                           identifier = list(list(value = "synthea-mrn-1")))),
      list(resource = list(resourceType = "ImagingStudy", id = "is1",
                           subject = list(reference = "Patient/p1"),
                           identifier = list(list(system = "urn:dicom:uid",
                                                  value = paste0(prefix, uid)))))
    )), file.path(dir, "p1.json"), auto_unbox = TRUE)
    expect_equal(link_synthea_cohort(ph$out_dir, dir)$gender, "female", info = prefix)
  }
})

# --- #20: OMOP mapping -------------------------------------------------------

test_that("#20 unmapped measurements and units become concept 0, with a warning", {
  sr <- list(measurements = data.frame(
    concept_meaning = c("Long Axis", "Standard Deviation", "Mean", "Volume"),
    unit_code = c("mm", "[hnsf'U]", "furlong", "mm3"),
    numeric_value = c(12, 30, 40, 50)
  ))
  expect_warning(
    expect_warning(feat <- to_omop_image_feature(sr), "Long Axis"),
    "furlong"
  )
  expect_equal(feat$image_feature_concept_id, c(0L, 0L, 3001420L, 3000963L))
  expect_equal(feat$unit_concept_id, c(8588L, 8554L, 0L, 8519L))
})

test_that("#20 one patient gets one person_id and a missing date stays missing", {
  root <- withr::local_tempdir()
  dicom_synthesize(file.path(root, "s1"), dims = c(8L, 8L, 2L), seed = 1L)
  dicom_synthesize(file.path(root, "s2"), dims = c(8L, 8L, 2L), seed = 2L,
                   extra_tags = list(StudyDate = ""))
  dicom_synthesize(file.path(root, "s3"), dims = c(8L, 8L, 2L), seed = 3L,
                   extra_tags = list(PatientID = "OTHER"))
  hd <- unique(read_dicom(root, wide = TRUE)[, c("SeriesInstanceUID", "PatientID", "StudyDate")])

  occ <- to_omop_image_occurrence(root)
  pid <- hd$PatientID[match(occ$image_series_uid, hd$SeriesInstanceUID)]
  expect_equal(length(unique(occ$person_id[pid == "SYNTH-PHI-0001"])), 1L)
  expect_equal(length(unique(occ$person_id)), 2L)
  no_date <- !nzchar(hd$StudyDate[match(occ$image_series_uid, hd$SeriesInstanceUID)])
  expect_identical(is.na(occ$image_occurrence_date), no_date)

  # Generated ids must not collide with the ones the caller supplied
  occ <- to_omop_image_occurrence(root, person_map = c(OTHER = 1L))
  expect_equal(unique(occ$person_id[pid == "OTHER"]), 1L)
  expect_false(1L %in% occ$person_id[pid == "SYNTH-PHI-0001"])
})

# --- #21: PS3.15 profile -----------------------------------------------------

test_that("#21 names of observers and content creators do not survive de-identification", {
  tags <- dicom_deid_profile("ps3.15")$tags
  expect_true(all(c("(0040,A075)", "(0070,0084)", "(0400,0561)") %in% tags$tag))

  ph <- dicom_synthesize(out_dir = withr::local_tempdir(), dims = c(8L, 8L, 1L),
    extra_tags = list(ContentCreatorName = "Doe^Jane", VerifyingObserverName = "Poe^Pat"))
  out <- withr::local_tempdir()
  dicom_deid(ph$out_dir, out_dir = out)
  h <- read_dicom_header(list.files(out, "\\.dcm$", full.names = TRUE, recursive = TRUE)[1L])
  expect_false(any(grepl("Doe|Poe", h$value)))
})

test_that("#21 the profile covers every attribute of PS3.15 Table E.1-1", {
  std <- utils::read.csv(test_path("fixtures", "ps3.15-table-e1-1.csv"))
  tags <- dicom_deid_profile("ps3.15")$tags
  expect_identical(setdiff(std$tag, tags$tag), character(0))
  # What the standard removes, blanks or replaces is never kept
  expect_false(any(tags$action[match(std$tag, tags$tag)] %in% c("K", "C")))
})

test_that("#21 names nested in SR sequences are replaced as well", {
  f <- withr::local_tempfile(fileext = ".dcm")
  person <- dcm_item(list(
    list(g = 0x0040, e = 0xA027, vr = "LO", value = "St Elsewhere"),
    list(g = 0x0040, e = 0xA075, vr = "PN", value = "Poe^Pat")
  ))
  text <- dcm_item(list(
    list(g = 0x0040, e = 0xA040, vr = "CS", value = "TEXT"),
    list(g = 0x0040, e = 0xA160, vr = "UT", value = "Seen by Dr Doe")
  ))
  make_dcm(f, list(
    list(g = 0x0008, e = 0x0018, vr = "UI", value = "1.2.3.4.5.6.7"),
    list(g = 0x0010, e = 0x0020, vr = "LO", value = "P1"),
    list(g = 0x0040, e = 0xA073, vr = "SQ", value = person),
    list(g = 0x0040, e = 0xA160, vr = "UT", value = "Seen by Dr Doe"),
    list(g = 0x0040, e = 0xA730, vr = "SQ", value = text)
  ))
  out <- withr::local_tempdir()
  dicom_deid(f, out_dir = out)
  bytes <- readBin(list.files(out, "\\.dcm$", full.names = TRUE)[1L], "raw", 1e5)
  txt <- rawToChar(bytes[bytes != as.raw(0L)])
  expect_false(grepl("Poe|Elsewhere|Doe", txt, useBytes = TRUE))
})

# --- #22: files that share a name --------------------------------------------

two_series_pacs <- function(env = parent.frame()) {
  pacs <- withr::local_tempdir(.local_envir = env)
  dicom_synthesize(file.path(pacs, "seriesA"), dims = c(8L, 8L, 2L), seed = 1L)
  dicom_synthesize(file.path(pacs, "seriesB"), dims = c(8L, 8L, 2L), seed = 2L)
  pacs
}

sop_uids <- function(files) sort(unique(read_dicom(files, wide = TRUE)$SOPInstanceUID))

test_that("#22 dicom_get() keeps every instance when file names collide", {
  hits <- dicom_find(dicom_connect(local_dir = two_series_pacs()))
  got <- dicom_get(hits, output_dir = withr::local_tempdir())
  expect_equal(length(unique(got)), 4L)
  expect_equal(sop_uids(got), sop_uids(hits$file))
})

test_that("#22 dicom_send() and dicomweb_stow() never overwrite another instance", {
  pacs <- two_series_pacs()
  a <- list.files(file.path(pacs, "seriesA"), full.names = TRUE)
  b <- list.files(file.path(pacs, "seriesB"), full.names = TRUE)
  stored <- function(d) list.files(d, full.names = TRUE, recursive = TRUE)

  for (send in list(dicom_send, function(f, conn) dicomweb_stow(conn, files = f))) {
    dest <- dicom_connect(local_dir = withr::local_tempdir())
    send(c(a, b), dest)
    expect_equal(sop_uids(stored(dest$local_dir)), sop_uids(c(a, b)))

    # One series after the other, then the first one again
    dest <- dicom_connect(local_dir = withr::local_tempdir())
    send(a, dest)
    send(b, dest)
    send(a, dest)
    expect_equal(sop_uids(stored(dest$local_dir)), sop_uids(c(a, b)))
    expect_equal(length(stored(dest$local_dir)), 4L)
  }
})
