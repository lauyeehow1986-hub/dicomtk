// JPEG 2000 (Part 1) and High-Throughput JPEG 2000 (Part 15) decoding via the
// OpenJPEG library.
//
// OpenJPEG is an optional build-time dependency: `configure` defines
// DICOMTK_HAVE_OPENJPEG when pkg-config finds libopenjp2, and additionally
// DICOMTK_HAVE_HTJ2K when that library is >= 2.5.0, the first release whose
// decoder understands HTJ2K codestreams. Without it every entry point below
// still compiles and simply reports that the codec is unavailable.
//
// Decoding covers these DICOM transfer syntaxes:
//   1.2.840.10008.1.2.4.90   JPEG 2000 Image Compression (Lossless Only)
//   1.2.840.10008.1.2.4.91   JPEG 2000 Image Compression
//   1.2.840.10008.1.2.4.201  HTJ2K (Lossless Only)
//   1.2.840.10008.1.2.4.202  HTJ2K (Lossless Only, RPCL)
//   1.2.840.10008.1.2.4.203  HTJ2K
//
// Encoding covers .90 and .91 only. OpenJPEG has no HTJ2K *encoder* (that
// would need OpenJPH), so .201/.202/.203 are decode-only.

#include "rcpp_dcmtk.h"
#include <Rcpp.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

#ifdef DICOMTK_HAVE_OPENJPEG
#include <openjpeg.h>
#endif

namespace dicomtk {

bool openjpeg_available() {
#ifdef DICOMTK_HAVE_OPENJPEG
  return true;
#else
  return false;
#endif
}

bool openjpeg_has_htj2k() {
#if defined(DICOMTK_HAVE_OPENJPEG) && defined(DICOMTK_HAVE_HTJ2K)
  return true;
#else
  return false;
#endif
}

std::string openjpeg_version() {
#ifdef DICOMTK_HAVE_OPENJPEG
  return std::string(opj_version());
#else
  return std::string();
#endif
}

bool is_j2k_transfer_syntax(const std::string& ts) {
  return ts == "1.2.840.10008.1.2.4.90" || ts == "1.2.840.10008.1.2.4.91" ||
         ts == "1.2.840.10008.1.2.4.201" || ts == "1.2.840.10008.1.2.4.202" ||
         ts == "1.2.840.10008.1.2.4.203";
}

bool is_htj2k_transfer_syntax(const std::string& ts) {
  return ts == "1.2.840.10008.1.2.4.201" || ts == "1.2.840.10008.1.2.4.202" ||
         ts == "1.2.840.10008.1.2.4.203";
}

#ifdef DICOMTK_HAVE_OPENJPEG

namespace {

// --- in-memory stream ------------------------------------------------------

struct MemStream {
  const OPJ_UINT8* data = nullptr;
  OPJ_SIZE_T size = 0;
  OPJ_SIZE_T pos = 0;
};

OPJ_SIZE_T mem_read(void* buffer, OPJ_SIZE_T nbytes, void* user) {
  MemStream* m = static_cast<MemStream*>(user);
  if (m == nullptr || m->pos >= m->size) return static_cast<OPJ_SIZE_T>(-1);
  OPJ_SIZE_T avail = m->size - m->pos;
  OPJ_SIZE_T take = (nbytes < avail) ? nbytes : avail;
  std::memcpy(buffer, m->data + m->pos, take);
  m->pos += take;
  return take;
}

OPJ_OFF_T mem_skip(OPJ_OFF_T nbytes, void* user) {
  MemStream* m = static_cast<MemStream*>(user);
  if (m == nullptr) return -1;
  if (nbytes < 0) {
    OPJ_SIZE_T back = static_cast<OPJ_SIZE_T>(-nbytes);
    if (back > m->pos) {
      OPJ_OFF_T moved = -static_cast<OPJ_OFF_T>(m->pos);
      m->pos = 0;
      return moved;
    }
    m->pos -= back;
    return nbytes;
  }
  OPJ_SIZE_T avail = m->size - m->pos;
  OPJ_SIZE_T take = (static_cast<OPJ_SIZE_T>(nbytes) < avail)
                        ? static_cast<OPJ_SIZE_T>(nbytes)
                        : avail;
  m->pos += take;
  return static_cast<OPJ_OFF_T>(take);
}

OPJ_BOOL mem_seek(OPJ_OFF_T nbytes, void* user) {
  MemStream* m = static_cast<MemStream*>(user);
  if (m == nullptr || nbytes < 0 ||
      static_cast<OPJ_SIZE_T>(nbytes) > m->size) {
    return OPJ_FALSE;
  }
  m->pos = static_cast<OPJ_SIZE_T>(nbytes);
  return OPJ_TRUE;
}

// OpenJPEG messages are collected into a string rather than written to
// stdout/stderr, which CRAN forbids. Only failures surface them, via
// Rcpp::stop().
void mem_msg(const char* msg, void* client) {
  if (msg == nullptr || client == nullptr) return;
  std::string* sink = static_cast<std::string*>(client);
  if (sink->size() < 1024) sink->append(msg);
}

// Random-access sink for the encoder: OpenJPEG writes mostly sequentially but
// seeks back to patch marker lengths, so writes must be able to land before
// the end of the buffer.
struct MemSink {
  std::vector<uint8_t> buf;
  OPJ_SIZE_T pos = 0;
  void grow_to(OPJ_SIZE_T n) {
    if (buf.size() < n) buf.resize(n, 0);
  }
};

OPJ_SIZE_T sink_write(void* buffer, OPJ_SIZE_T nbytes, void* user) {
  MemSink* m = static_cast<MemSink*>(user);
  if (m == nullptr || nbytes == 0) return static_cast<OPJ_SIZE_T>(-1);
  m->grow_to(m->pos + nbytes);
  std::memcpy(m->buf.data() + m->pos, buffer, nbytes);
  m->pos += nbytes;
  return nbytes;
}

OPJ_OFF_T sink_skip(OPJ_OFF_T nbytes, void* user) {
  MemSink* m = static_cast<MemSink*>(user);
  if (m == nullptr) return -1;
  if (nbytes < 0) {
    OPJ_SIZE_T back = static_cast<OPJ_SIZE_T>(-nbytes);
    if (back > m->pos) return -1;
    m->pos -= back;
    return nbytes;
  }
  m->pos += static_cast<OPJ_SIZE_T>(nbytes);
  m->grow_to(m->pos);
  return nbytes;
}

OPJ_BOOL sink_seek(OPJ_OFF_T nbytes, void* user) {
  MemSink* m = static_cast<MemSink*>(user);
  if (m == nullptr || nbytes < 0) return OPJ_FALSE;
  m->pos = static_cast<OPJ_SIZE_T>(nbytes);
  m->grow_to(m->pos);
  return OPJ_TRUE;
}

// Frees OpenJPEG handles on every exit path, including Rcpp::stop().
struct OpjHandles {
  opj_codec_t* codec = nullptr;
  opj_stream_t* stream = nullptr;
  opj_image_t* image = nullptr;
  ~OpjHandles() {
    if (codec != nullptr) opj_destroy_codec(codec);
    if (stream != nullptr) opj_stream_destroy(stream);
    if (image != nullptr) opj_image_destroy(image);
  }
};

// Trailing whitespace/newlines from OpenJPEG make poor error text.
std::string tidy(std::string s) {
  while (!s.empty() &&
         (s.back() == '\n' || s.back() == '\r' || s.back() == ' ')) {
    s.pop_back();
  }
  return s;
}

}  // namespace

J2kFrameInfo decode_j2k_frame_bytes(const uint8_t* data, std::size_t len,
                                    int bits_allocated,
                                    int pixel_representation,
                                    std::vector<uint8_t>& out) {
  if (data == nullptr || len < 4) {
    Rcpp::stop("Empty or truncated JPEG 2000 codestream in pixel data.");
  }

  // JP2 container (signature box) versus a bare J2K codestream.
  static const uint8_t kJp2Sig[8] = {0x00, 0x00, 0x00, 0x0C,
                                     0x6A, 0x50, 0x20, 0x20};
  OPJ_CODEC_FORMAT fmt;
  if (len >= 8 && std::memcmp(data, kJp2Sig, 8) == 0) {
    fmt = OPJ_CODEC_JP2;
  } else if (data[0] == 0xFF && data[1] == 0x4F) {
    fmt = OPJ_CODEC_J2K;
  } else {
    Rcpp::stop(
        "Pixel data fragment is not a JPEG 2000 codestream "
        "(expected SOC marker FF4F or a JP2 signature box).");
  }

  MemStream mem;
  mem.data = reinterpret_cast<const OPJ_UINT8*>(data);
  mem.size = static_cast<OPJ_SIZE_T>(len);
  mem.pos = 0;

  std::string log;
  OpjHandles h;

  h.stream = opj_stream_default_create(OPJ_TRUE);  // read-only stream
  if (h.stream == nullptr) {
    Rcpp::stop("OpenJPEG could not allocate a decoding stream.");
  }
  opj_stream_set_user_data(h.stream, &mem, nullptr);
  opj_stream_set_user_data_length(h.stream, mem.size);
  opj_stream_set_read_function(h.stream, mem_read);
  opj_stream_set_skip_function(h.stream, mem_skip);
  opj_stream_set_seek_function(h.stream, mem_seek);

  h.codec = opj_create_decompress(fmt);
  if (h.codec == nullptr) {
    Rcpp::stop("OpenJPEG could not create a JPEG 2000 decoder.");
  }
  opj_set_error_handler(h.codec, mem_msg, &log);
  opj_set_warning_handler(h.codec, mem_msg, &log);
  opj_set_info_handler(h.codec, nullptr, nullptr);

  opj_dparameters_t params;
  opj_set_default_decoder_parameters(&params);
  if (!opj_setup_decoder(h.codec, &params)) {
    Rcpp::stop("OpenJPEG decoder setup failed. " + tidy(log));
  }

  if (!opj_read_header(h.stream, h.codec, &h.image) || h.image == nullptr) {
    Rcpp::stop("OpenJPEG could not read the JPEG 2000 header. " + tidy(log));
  }
  if (!opj_decode(h.codec, h.stream, h.image)) {
    Rcpp::stop("OpenJPEG could not decode the JPEG 2000 codestream. " +
               tidy(log));
  }
  opj_end_decompress(h.codec, h.stream);

  const OPJ_UINT32 ncomp = h.image->numcomps;
  if (ncomp == 0 || h.image->comps == nullptr) {
    Rcpp::stop("JPEG 2000 codestream decoded to zero components.");
  }

  const opj_image_comp_t& c0 = h.image->comps[0];
  for (OPJ_UINT32 i = 0; i < ncomp; ++i) {
    const opj_image_comp_t& c = h.image->comps[i];
    if (c.data == nullptr) {
      Rcpp::stop("JPEG 2000 component " + std::to_string(i) +
                 " decoded to no data.");
    }
    if (c.w != c0.w || c.h != c0.h) {
      Rcpp::stop(
          "Sub-sampled JPEG 2000 components are not supported "
          "(component sizes differ).");
    }
  }

  J2kFrameInfo info;
  info.width = static_cast<int>(c0.w);
  info.height = static_cast<int>(c0.h);
  info.components = static_cast<int>(ncomp);
  info.precision = static_cast<int>(c0.prec);
  info.is_signed = (c0.sgnd != 0);
  info.color_space = static_cast<int>(h.image->color_space);

  const int bytes_per_sample = (bits_allocated + 7) / 8;
  if (bytes_per_sample < 1 || bytes_per_sample > 4) {
    Rcpp::stop("Unsupported BitsAllocated (" + std::to_string(bits_allocated) +
               ") for JPEG 2000 pixel data.");
  }

  // PS3.5 A.4.4: the codestream's own sign is authoritative, but files do
  // exist whose PixelRepresentation disagrees with it. Shift by half the
  // range so the written bytes mean what PixelRepresentation says, matching
  // what pydicom/pylibjpeg do.
  int32_t shift = 0;
  const int prec = info.precision > 0 ? info.precision : bits_allocated;
  if (prec > 31) {
    Rcpp::stop("JPEG 2000 pixel data with " + std::to_string(prec) +
               " bits per sample is not supported (at most 31).");
  }
  if (pixel_representation == 1 && !info.is_signed) {
    shift = -(static_cast<int32_t>(1) << (prec - 1));
  } else if (pixel_representation == 0 && info.is_signed) {
    shift = (static_cast<int32_t>(1) << (prec - 1));
  }
  info.sign_shifted = (shift != 0);

  const std::size_t npix =
      static_cast<std::size_t>(info.width) * static_cast<std::size_t>(info.height);
  out.reserve(out.size() + npix * ncomp * static_cast<std::size_t>(bytes_per_sample));

  // Written pixel-interleaved (PlanarConfiguration 0), little endian.
  for (std::size_t p = 0; p < npix; ++p) {
    for (OPJ_UINT32 ci = 0; ci < ncomp; ++ci) {
      int32_t v = h.image->comps[ci].data[p] + shift;
      switch (bytes_per_sample) {
        case 1:
          out.push_back(static_cast<uint8_t>(v & 0xFF));
          break;
        case 2: {
          uint16_t u = static_cast<uint16_t>(v & 0xFFFF);
          out.push_back(static_cast<uint8_t>(u & 0xFF));
          out.push_back(static_cast<uint8_t>((u >> 8) & 0xFF));
          break;
        }
        default: {
          uint32_t u = static_cast<uint32_t>(v);
          out.push_back(static_cast<uint8_t>(u & 0xFF));
          out.push_back(static_cast<uint8_t>((u >> 8) & 0xFF));
          out.push_back(static_cast<uint8_t>((u >> 16) & 0xFF));
          out.push_back(static_cast<uint8_t>((u >> 24) & 0xFF));
          break;
        }
      }
    }
  }

  return info;
}

std::vector<uint8_t> encode_j2k_frame(const uint8_t* data, std::size_t len,
                                      const J2kEncodeSpec& spec) {
  if (data == nullptr) {
    Rcpp::stop("No pixel data to JPEG 2000 compress.");
  }
  if (spec.width <= 0 || spec.height <= 0 || spec.samples <= 0) {
    Rcpp::stop("Invalid image geometry for JPEG 2000 compression.");
  }
  if (spec.samples > 4) {
    Rcpp::stop("JPEG 2000 compression supports at most 4 samples per pixel.");
  }

  const int bytes_per_sample = (spec.bits_allocated + 7) / 8;
  if (bytes_per_sample < 1 || bytes_per_sample > 4) {
    Rcpp::stop("Unsupported BitsAllocated (" +
               std::to_string(spec.bits_allocated) +
               ") for JPEG 2000 compression.");
  }
  const std::size_t npix = static_cast<std::size_t>(spec.width) *
                           static_cast<std::size_t>(spec.height);
  const std::size_t need = npix * static_cast<std::size_t>(spec.samples) *
                           static_cast<std::size_t>(bytes_per_sample);
  if (len < need) {
    Rcpp::stop("Pixel data is " + std::to_string(len) + " bytes but " +
               std::to_string(need) + " are needed for a " +
               std::to_string(spec.width) + "x" + std::to_string(spec.height) +
               " frame.");
  }

  int prec = spec.bits_stored > 0 ? spec.bits_stored : spec.bits_allocated;
  if (prec < 1 || prec > spec.bits_allocated) prec = spec.bits_allocated;
  // JPEG 2000 Part 1 allows up to 38 bits, but OpenJPEG implements at most 31.
  if (prec > 31) {
    Rcpp::stop(
        "JPEG 2000 compression supports at most 31 bits per sample, but this "
        "image stores " + std::to_string(prec) +
        ". Keep it uncompressed or use RLE (dicom_compress(method = \"rle\")).");
  }

  // Build the OpenJPEG image.
  opj_image_cmptparm_t cmptparm[4];
  std::memset(cmptparm, 0, sizeof(cmptparm));
  for (int c = 0; c < spec.samples; ++c) {
    cmptparm[c].dx = 1;
    cmptparm[c].dy = 1;
    cmptparm[c].w = static_cast<OPJ_UINT32>(spec.width);
    cmptparm[c].h = static_cast<OPJ_UINT32>(spec.height);
    cmptparm[c].x0 = 0;
    cmptparm[c].y0 = 0;
    cmptparm[c].prec = static_cast<OPJ_UINT32>(prec);
#if OPJ_VERSION_MAJOR == 2 && OPJ_VERSION_MINOR < 5
    cmptparm[c].bpp = static_cast<OPJ_UINT32>(prec);
#endif
    cmptparm[c].sgnd = spec.pixel_representation == 1 ? 1 : 0;
  }

  OPJ_COLOR_SPACE cs = (spec.samples >= 3) ? OPJ_CLRSPC_SRGB : OPJ_CLRSPC_GRAY;
  std::string log;
  OpjHandles h;
  h.image = opj_image_create(static_cast<OPJ_UINT32>(spec.samples), cmptparm, cs);
  if (h.image == nullptr) {
    Rcpp::stop("OpenJPEG could not allocate an image for compression.");
  }
  h.image->x0 = 0;
  h.image->y0 = 0;
  h.image->x1 = static_cast<OPJ_UINT32>(spec.width);
  h.image->y1 = static_cast<OPJ_UINT32>(spec.height);

  // Copy DICOM samples into per-component planes, honouring both pixel- and
  // plane-interleaved sources. Bits outside BitsStored carry no pixel value
  // (PS3.5 C.7.6.3), so shift by HighBit and mask exactly as the pixel reader
  // does; otherwise padding bits would be compressed as if they were data.
  const bool sgnd = spec.pixel_representation == 1;
  const int high_bit = (spec.high_bit >= 0 && spec.high_bit < spec.bits_allocated)
                           ? spec.high_bit
                           : prec - 1;
  const int shift_right = std::max(0, (high_bit + 1) - prec);
  const uint64_t value_mask = (prec >= 64) ? ~0ULL
                                           : ((1ULL << prec) - 1ULL);
  const uint64_t sign_bit = 1ULL << (prec - 1);

  for (int c = 0; c < spec.samples; ++c) {
    int32_t* dst = h.image->comps[c].data;
    for (std::size_t p = 0; p < npix; ++p) {
      std::size_t idx = spec.planar ? (static_cast<std::size_t>(c) * npix + p)
                                    : (p * static_cast<std::size_t>(spec.samples) +
                                       static_cast<std::size_t>(c));
      const uint8_t* s = data + idx * static_cast<std::size_t>(bytes_per_sample);
      uint64_t u = 0;
      for (int b = bytes_per_sample - 1; b >= 0; --b) {
        u = (u << 8) | static_cast<uint64_t>(s[b]);
      }
      u = (u >> shift_right) & value_mask;
      int32_t v;
      if (sgnd && (u & sign_bit)) {
        v = static_cast<int32_t>(static_cast<int64_t>(u | ~value_mask));
      } else {
        v = static_cast<int32_t>(u);
      }
      dst[p] = v;
    }
    Rcpp::checkUserInterrupt();
  }

  opj_cparameters_t params;
  opj_set_default_encoder_parameters(&params);
  params.cod_format = 0;      // raw J2K codestream, as DICOM encapsulates it
  params.tcp_numlayers = 1;
  params.cp_disto_alloc = 1;
  if (spec.lossless) {
    params.tcp_rates[0] = 0;  // 0 means lossless in OpenJPEG's rate allocation
    params.irreversible = 0;  // 5/3 reversible wavelet
  } else {
    double rate = spec.rate > 1.0 ? spec.rate : 10.0;
    params.tcp_rates[0] = static_cast<float>(rate);
    params.irreversible = 1;  // 9/7 irreversible wavelet
  }
  // The multi-component transform is only defined for >= 3 components.
  params.tcp_mct = (spec.samples >= 3 && spec.use_mct) ? 1 : 0;

  // 2^(numresolution-1) must fit inside the image.
  int smaller = spec.width < spec.height ? spec.width : spec.height;
  int numres = 1;
  while (numres < 6 && (1 << numres) <= smaller) ++numres;
  params.numresolution = numres;

  h.codec = opj_create_compress(OPJ_CODEC_J2K);
  if (h.codec == nullptr) {
    Rcpp::stop("OpenJPEG could not create a JPEG 2000 encoder.");
  }
  opj_set_error_handler(h.codec, mem_msg, &log);
  opj_set_warning_handler(h.codec, mem_msg, &log);
  opj_set_info_handler(h.codec, nullptr, nullptr);

  if (!opj_setup_encoder(h.codec, &params, h.image)) {
    Rcpp::stop("OpenJPEG encoder setup failed. " + tidy(log));
  }

  MemSink sink;
  h.stream = opj_stream_default_create(OPJ_FALSE);  // write stream
  if (h.stream == nullptr) {
    Rcpp::stop("OpenJPEG could not allocate an encoding stream.");
  }
  opj_stream_set_user_data(h.stream, &sink, nullptr);
  opj_stream_set_write_function(h.stream, sink_write);
  opj_stream_set_skip_function(h.stream, sink_skip);
  opj_stream_set_seek_function(h.stream, sink_seek);

  if (!opj_start_compress(h.codec, h.image, h.stream)) {
    Rcpp::stop("OpenJPEG could not start compression. " + tidy(log));
  }
  if (!opj_encode(h.codec, h.stream)) {
    Rcpp::stop("OpenJPEG could not encode the frame. " + tidy(log));
  }
  if (!opj_end_compress(h.codec, h.stream)) {
    Rcpp::stop("OpenJPEG could not finish compression. " + tidy(log));
  }

  // The sink is only as long as the farthest byte written.
  if (sink.buf.size() < sink.pos) sink.buf.resize(sink.pos, 0);
  if (sink.buf.empty()) {
    Rcpp::stop("OpenJPEG produced an empty JPEG 2000 codestream.");
  }
  return sink.buf;
}

#else  // !DICOMTK_HAVE_OPENJPEG

std::vector<uint8_t> encode_j2k_frame(const uint8_t*, std::size_t,
                                      const J2kEncodeSpec&) {
  Rcpp::stop(
      "dicomtk was built without OpenJPEG, so JPEG 2000 compression is not "
      "available. Install OpenJPEG and reinstall dicomtk from source.");
}

J2kFrameInfo decode_j2k_frame_bytes(const uint8_t*, std::size_t, int, int,
                                    std::vector<uint8_t>&) {
  Rcpp::stop(
      "dicomtk was built without OpenJPEG, so JPEG 2000 and HTJ2K pixel data "
      "cannot be decoded in-process. Install OpenJPEG (>= 2.5 for HTJ2K) and "
      "reinstall dicomtk, or use dicom_decompress(backend = \"cli\").");
}

#endif  // DICOMTK_HAVE_OPENJPEG

}  // namespace dicomtk

// [[Rcpp::export]]
bool cpp_has_openjpeg() { return dicomtk::openjpeg_available(); }

// [[Rcpp::export]]
bool cpp_has_htj2k() { return dicomtk::openjpeg_has_htj2k(); }

// [[Rcpp::export]]
std::string cpp_openjpeg_version() { return dicomtk::openjpeg_version(); }
