#' DICOM Segmentation S3 Class
#'
#' Constructs a `dicom_seg` spatial segmentation object inheriting from
#' [dicom_volume].
#'
#' @param mask A 3D integer array (`[rows, cols, slices]`) or 4D array (`[rows, cols, slices, segments]`).
#' @param ref_volume Reference [dicom_volume] object providing geometry, spatial
#'   affine matrix, and slice spacing.
#' @param segments A data frame or tibble with segment metadata containing at
#'   minimum `segment_id` and `label`.
#'
#' @return A `dicom_seg` object inheriting from `dicom_volume`.
#' @export
#' @examples
#' synth <- dicom_synthesize(modality = "CT", dims = c(32L, 32L, 4L))
#' vol <- read_dicom_volume(synth$files)
#' m <- array(0L, dim = c(32L, 32L, 4L))
#' m[10:20, 10:20, 2:3] <- 1L
#' seg_meta <- tibble::tibble(segment_id = 1L, label = "Liver")
#' seg <- dicom_seg(m, vol, seg_meta)
#' print(seg)
dicom_seg <- function(mask, ref_volume, segments = NULL) {
  if (!inherits(ref_volume, "dicom_volume")) {
    rlang::abort("`ref_volume` must be a `dicom_volume` object.")
  }
  if (!is.array(mask) || length(dim(mask)) < 3L) {
    rlang::abort("`mask` must be an array with at least 3 dimensions.")
  }
  ref_dims <- dim(ref_volume$voxels %||% ref_volume$array)[1:3]
  if (!identical(as.integer(dim(mask)[1:3]), as.integer(ref_dims))) {
    cli::cli_abort(c(
      "The spatial dimensions of {.arg mask} and {.arg ref_volume} differ.",
      "x" = "{.arg mask} is {paste(dim(mask)[1:3], collapse = ' x ')}; {.arg ref_volume} is {paste(ref_dims, collapse = ' x ')}."
    ))
  }

  if (is.null(segments)) {
    segments <- tibble::tibble(
      segment_id = 1L,
      label = "Segment_1",
      category = "Anatomy",
      type = "binary",
      algorithm_type = "MANUAL",
      anatomic_region = "Unknown",
      property_category = "Tissue"
    )
  }

  # Construct using new_dicom_volume and subclass as dicom_seg
  vol <- new_dicom_volume(
    voxels = mask,
    affine = ref_volume$affine,
    coord_system = ref_volume$coord_system %||% "LPS",
    spacing = ref_volume$spacing,
    direction = ref_volume$direction,
    frame_meta = ref_volume$frame_meta,
    uids = ref_volume$uids,
    modality = "SEG",
    units = "binary"
  )

  vol$array <- mask
  vol$mask <- mask
  vol$segments <- tibble::as_tibble(segments)
  vol$source_volume_uid <- vol_uid(ref_volume, "series") %||%
                           ref_volume$header$SeriesInstanceUID[[1L]] %||%
                           "1.2.826.0.1.3680043.9.1"

  class(vol) <- c("dicom_seg", class(vol))
  vol
}

#' Convert a Multi-Segment `dicom_seg` to a 3D Integer Label-Map
#'
#' Flattens a 4D multi-segment [dicom_seg] (`[rows, cols, slices, segments]`) or
#' 3D binary/labelmap [dicom_seg] into a single 3D integer label-map volume where
#' each voxel holds the integer `segment_id` (`0L` for background). When segments
#' overlap, higher `segment_id` values take precedence by default (`conflict = "last"`),
#' or lower `segment_id` values when `conflict = "first"`.
#'
#' @param seg A [dicom_seg] object.
#' @param conflict Conflict resolution policy for overlapping segments:
#'   `"last"` (default) or `"first"`.
#'
#' @return A 3D integer [dicom_seg] object with `type = "labelmap"`.
#' @export
#' @examples
#' synth <- dicom_synthesize(modality = "CT", dims = c(16L, 16L, 4L))
#' vol <- read_dicom_volume(synth[["out_dir"]])
#' m4 <- array(0L, dim = c(16L, 16L, 4L, 2L))
#' m4[3:7, 3:7, 2L, 1L] <- 1L
#' m4[10:14, 10:14, 2L, 2L] <- 1L
#' seg4 <- dicom_seg(m4, vol, tibble::tibble(segment_id = 1:2, label = c("Left", "Right")))
#' lmap <- as_labelmap(seg4)
#' dim(lmap)
as_labelmap <- function(seg, conflict = c("last", "first")) {
  if (!inherits(seg, "dicom_seg")) {
    rlang::abort("`seg` must be a `dicom_seg` object.")
  }
  conflict <- match.arg(conflict)
  vox <- seg$voxels %||% seg$array
  d <- dim(vox)

  if (length(d) == 3L) {
    out_arr <- array(as.integer(vox), dim = d)
  } else if (length(d) == 4L) {
    out_arr <- array(0L, dim = d[1:3])
    n_seg <- d[4L]
    seg_ids <- if (!is.null(seg$segments) && nrow(seg$segments) == n_seg) {
      as.integer(seg$segments$segment_id)
    } else {
      seq_len(n_seg)
    }
    idx_order <- if (identical(conflict, "last")) seq_len(n_seg) else rev(seq_len(n_seg))
    for (k in idx_order) {
      layer <- vox[, , , k] > 0
      out_arr[layer] <- seg_ids[k]
    }
  } else {
    rlang::abort("`seg` array must have 3 or 4 dimensions.")
  }

  seg_meta <- seg$segments
  if (!is.null(seg_meta) && nrow(seg_meta) > 0L) {
    seg_meta$type <- "labelmap"
  }
  dicom_seg(mask = out_arr, ref_volume = seg, segments = seg_meta)
}

#' Write DICOM Segmentation Object (`dcmseg`)
#'
#' Writes a [dicom_seg] object to a standard DICOM Segmentation file (PS3.3 C.8.20).
#'
#' @param seg A [dicom_seg] object.
#' @param file Path to the output DICOM file.
#'
#' @return Character path to the written DICOM file (invisibly).
#' @export
#' @examples
#' synth <- dicom_synthesize(modality = "CT", dims = c(32L, 32L, 4L))
#' vol <- read_dicom_volume(synth$files)
#' m <- array(0L, dim = c(32L, 32L, 4L))
#' m[5:15, 5:15, 2L] <- 1L
#' seg <- dicom_seg(m, vol)
#' tmp_f <- file.path(tempdir(), "test_write_seg.dcm")
#' write_dicom_seg(seg, tmp_f)
#' file.exists(tmp_f)
#' unlink(tmp_f)
write_dicom_seg <- function(seg, file) {
  if (!inherits(seg, "dicom_seg")) {
    rlang::abort("`seg` must be a `dicom_seg` object.")
  }

  vox <- seg$array %||% seg$voxels
  dims <- dim(vox)
  h <- dims[1L]
  w <- dims[2L]
  n_slices <- dims[3L]
  segs <- seg$segments
  n_seg <- max(nrow(segs), 1L)
  if (length(dims) == 4L && dims[4L] != n_seg) {
    cli::cli_abort("{.arg seg} has {dims[4L]} mask layer{?s} but {n_seg} row{?s} in {.field segments}.")
  }
  labels <- as.character(segs$label %||% "DICOMTK_SEG")
  labels[is.na(labels) | !nzchar(labels)] <- "Segment"

  # Binary SEG pixel data is one 1-bit stream: frames (row-major within each
  # frame) follow each other with no per-frame padding (PS3.5 8.1.1). Frames are
  # stored segment by segment, slice by slice.
  bits <- unlist(lapply(seq_len(n_seg), function(i) {
    # A single 3D segment is everything that is not background
    m <- if (n_seg == 1L && length(dims) == 3L) vox != 0 else seg_roi_mask(vox, i, segs$segment_id[i])
    as.integer(aperm(array(m, dims[1:3]), c(2L, 1L, 3L)))
  }), use.names = FALSE)

  # Geometry of every frame, and the source image it was drawn on
  ds <- function(x) paste(trimws(formatC(x, digits = 10L, format = "g")), collapse = "\\")
  positions <- voxel_to_world(seg, cbind(1, 1, seq_len(n_slices)), index_base = 1L)
  meta <- seg$frame_meta
  meta_col <- function(name) {
    if (!is.null(meta) && name %in% names(meta) && nrow(meta) >= n_slices) {
      as.character(meta[[name]])[seq_len(n_slices)]
    } else {
      rep(NA_character_, n_slices)
    }
  }
  src_uid <- meta_col("SOPInstanceUID")
  src_class <- meta_col("SOPClassUID")
  src_class[is.na(src_class)] <- seg$uids$sop_class_uid %||% NA_character_
  src_frame <- meta_col("frame")
  multiframe <- anyDuplicated(src_uid) > 0L

  frame_item <- function(k, i) {
    item <- list(
      `(0020,9111)` = list(list(`(0020,9157)` = paste(i, k, sep = "\\"))),
      `(0020,9113)` = list(list(`(0020,0032)` = ds(positions[k, ]))),
      `(0062,000A)` = list(list(`(0062,000B)` = as.character(i)))
    )
    if (!is.na(src_uid[k]) && !is.na(src_class[k])) {
      ref <- list(`(0008,1150)` = src_class[k], `(0008,1155)` = src_uid[k])
      if (multiframe && !is.na(src_frame[k])) ref[["(0008,1160)"]] <- src_frame[k]
      ref[["(0040,A170)"]] <- list(list(
        `(0008,0100)` = "121322", `(0008,0102)` = "DCM",
        `(0008,0104)` = "Source image for image processing operation"
      ))
      item[["(0008,9124)"]] <- list(list(
        `(0008,2112)` = list(ref),
        `(0008,9215)` = list(list(
          `(0008,0100)` = "113076", `(0008,0102)` = "DCM", `(0008,0104)` = "Segmentation"
        ))
      ))
    }
    item
  }
  per_frame <- unlist(lapply(seq_len(n_seg), function(i) {
    lapply(seq_len(n_slices), frame_item, i = i)
  }), recursive = FALSE)

  tissue <- list(list(`(0008,0100)` = "85756007", `(0008,0102)` = "SCT", `(0008,0104)` = "Tissue"))
  algorithm <- toupper(as.character(segs[["algorithm_type"]] %||% rep("MANUAL", n_seg)))
  algorithm[!algorithm %in% c("AUTOMATIC", "SEMIAUTOMATIC", "MANUAL")] <- "MANUAL"
  segment_items <- lapply(seq_len(n_seg), function(i) {
    item <- list(
      `(0062,0003)` = tissue,
      `(0062,0004)` = as.character(i),
      `(0062,0005)` = labels[i],
      `(0062,0008)` = algorithm[i]
    )
    if (algorithm[i] != "MANUAL") item[["(0062,0009)"]] <- "dicomtk"
    item[["(0062,000F)"]] <- tissue
    item
  })

  spacing <- as.double(seg$spacing)
  shared <- list(
    `(0020,9116)` = list(list(`(0020,0037)` = ds(c(seg$direction$d_row, seg$direction$d_col)))),
    `(0028,9110)` = list(list(
      `(0018,0050)` = ds(spacing[3L]),
      `(0018,0088)` = ds(spacing[3L]),
      `(0028,0030)` = ds(spacing[1:2])
    ))
  )

  # The object belongs to the patient, study and frame of reference it segments
  top <- function(name) {
    v <- meta_col(name)[1L]
    if (is.na(v)) "" else v
  }
  now <- Sys.time()
  dim_uid <- cpp_hmac_uid(raw(32L), paste(tempfile("dim"), format(Sys.time(), "%Y%m%d%H%M%OS6")))
  tags <- c(
    SOPClassUID = "1.2.840.10008.5.1.4.1.1.66.4",
    Modality = "SEG",
    PatientName = top("PatientName"),
    PatientID = top("PatientID"),
    PatientBirthDate = top("PatientBirthDate"),
    PatientSex = top("PatientSex"),
    StudyDate = top("StudyDate"),
    StudyTime = top("StudyTime"),
    AccessionNumber = top("AccessionNumber"),
    ReferringPhysicianName = top("ReferringPhysicianName"),
    StudyID = top("StudyID"),
    ContentDate = format(now, "%Y%m%d"),
    ContentTime = format(now, "%H%M%S"),
    Manufacturer = "dicomtk",
    SeriesNumber = "1",
    InstanceNumber = "1",
    ImageType = "DERIVED\\PRIMARY",
    ContentLabel = if (n_seg == 1L) labels[1L] else "SEGMENTATION",
    ContentDescription = "",
    ContentCreatorName = "",
    LossyImageCompression = "00",
    SegmentationType = "BINARY",
    NumberOfFrames = as.character(n_seg * n_slices),
    Rows = as.character(h),
    Columns = as.character(w)
  )
  study_uid <- vol_uid(seg, "study")
  if (!is.null(study_uid)) tags[["StudyInstanceUID"]] <- study_uid
  frame_uid <- seg$uids$frame_of_reference_uid
  if (length(frame_uid) && !is.na(frame_uid[1L]) && nzchar(frame_uid[1L])) {
    tags[["FrameOfReferenceUID"]] <- frame_uid[1L]
  }

  temp_base <- tempfile(fileext = ".dcm")
  on.exit(unlink(temp_base), add = TRUE)
  cpp_write_dicom_dataset(
    temp_base, names(tags), unname(tags),
    list(
      `(0062,0002)` = segment_items,
      `(0020,9221)` = list(list(`(0020,9164)` = dim_uid)),
      `(0020,9222)` = list(
        list(`(0020,9164)` = dim_uid, `(0020,9165)` = "(0062,000B)", `(0020,9167)` = "(0062,000A)"),
        list(`(0020,9164)` = dim_uid, `(0020,9165)` = "(0020,0032)", `(0020,9167)` = "(0020,9113)")
      ),
      `(5200,9229)` = list(shared),
      `(5200,9230)` = per_frame
    )
  )
  cpp_write_dicom_raw_pixels(
    in_dcm_path = normalizePath(temp_base, mustWork = TRUE),
    out_dcm_path = normalizePath(file, mustWork = FALSE),
    raw_pixel_bytes = cpp_pack_bits(bits),
    bits_allocated = 1L,
    bits_stored = 1L,
    high_bit = 0L,
    pixel_representation = 0L,
    samples_per_pixel = 1L,
    number_of_frames = n_seg * n_slices
  )

  invisible(file)
}

# Internal: 3D logical mask of segment `i`, whose number is `id`. A 4D array has
# one layer per segment; a 3D array is a label map that stores segment numbers.
seg_roi_mask <- function(vox, i, id) {
  d <- dim(vox)
  if (length(d) == 4L) {
    if (i > d[4L]) {
      cli::cli_abort("Segment {i} has no layer in the 4D mask, which has {d[4L]}.")
    }
    return(array(vox[, , , i] > 0, dim = d[1:3]))
  }
  vox == id
}
