#ifndef RCPP_DCMTK_H
#define RCPP_DCMTK_H

#include <Rcpp.h>
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <cmath>
#include <string>
#include <vector>
#include <map>
#include <memory>
#include <fstream>
#include <sstream>
#include <iomanip>
#include <algorithm>
#include <random>
#include <chrono>

#include "dcmtk_dict_builtin.h"

#ifdef DICOMTK_HAVE_DCMTK
#include "dcmtk/config/osconfig.h"
#include "dcmtk/dcmdata/dctk.h"
#include "dcmtk/dcmdata/dcistrmf.h"
#include "dcmtk/dcmdata/dcrledrg.h"
#include "dcmtk/dcmdata/dcrleerg.h"
#include "dcmtk/dcmimgle/dcmimage.h"
#include "dcmtk/dcmimage/diregist.h"
#include "dcmtk/dcmjpeg/djdecode.h"
#include "dcmtk/dcmjpeg/djencode.h"
#ifdef DICOMTK_HAVE_DCMJPLS
#include "dcmtk/dcmjpls/djdecode.h"
#include "dcmtk/dcmjpls/djencode.h"
#endif
#endif

namespace dicomtk {

struct DcmElementRecord {
  uint16_t group = 0;
  uint16_t element = 0;
  std::string vr;
  uint32_t length = 0;
  std::string name;
  std::string keyword;
  std::string vm;
  std::string value_str;
  std::vector<uint8_t> raw_bytes;
  int depth = 0;
  std::string seq_path;
  std::vector<std::vector<DcmElementRecord>> items;
};

// Specific Character Set (0008,0005), see rcpp_charset.cpp.
struct CharsetSpec {
  std::vector<std::string> terms;
  bool iso2022 = false;
};
CharsetSpec parse_charset(const std::string& value);
bool is_charset_vr(const std::string& vr);
bool needs_charset_decode(const uint8_t* data, std::size_t len);
std::string decode_to_utf8(const std::string& bytes, const CharsetSpec& cs, bool is_pn);

struct DcmParsedFile {
  std::string filepath;
  bool valid_dicom = false;
  bool has_preamble = false;
  std::string transfer_syntax = "1.2.840.10008.1.2.1"; // Explicit VR Little Endian default
  bool explicit_vr = true;
  bool big_endian = false;
  bool deflated = false;
  bool encapsulated_pixels = false;
  // Character set in effect while parsing (restored after each sequence item).
  CharsetSpec charset;
  // Image attributes seen so far, used to resolve ambiguous VRs (US or SS,
  // OB or OW) of Implicit VR data sets.
  int pixel_representation = 0;
  int bits_allocated = 16;
  // Native pixel_data is always stored little endian, even for Big Endian
  // sources, and text values of charset-affected VRs are always UTF-8.

  std::vector<DcmElementRecord> elements;
  std::vector<uint8_t> pixel_data;
  std::vector<std::vector<uint8_t>> pixel_fragments;
};

// Dictionary lookup helpers
const DcmDictEntry* lookup_dict_tag(uint16_t group, uint16_t element);
const DcmDictEntry* lookup_dict_keyword(const std::string& keyword_or_tag);
bool parse_tag_string(const std::string& str, uint16_t& group, uint16_t& element);
std::string format_tag(uint16_t group, uint16_t element);

// Core parser & writer
bool check_is_dicom_file(const std::string& path);
DcmParsedFile parse_dicom_file(const std::string& path, bool stop_at_pixels = false, int max_depth = 8);
bool write_dicom_file(const DcmParsedFile& dcm, const std::string& out_path);

// Writing & mutation helpers
std::string normalize_explicit_vr(const std::string& vr_in);
bool is_string_vr_write(const std::string& vr);
bool resolve_tag_or_keyword(const std::string& query,
                            uint16_t& group,
                            uint16_t& element,
                            const DcmDictEntry*& dict_out);
void upsert_tag(DcmParsedFile& dcm,
                uint16_t group,
                uint16_t element,
                const std::string& val_str);
void upsert_sq_tag(DcmParsedFile& dcm,
                   uint16_t group,
                   uint16_t element,
                   std::vector<std::vector<DcmElementRecord>>&& sq_items);
std::vector<std::vector<DcmElementRecord>> r_list_to_sq_items(const Rcpp::List& seq_list,
                                                             int depth = 1);

// RLE codec helpers
std::vector<uint8_t> decode_rle_segment(const uint8_t* data, std::size_t len, std::size_t expected_size);
std::vector<uint8_t> decode_rle_frame(const std::vector<uint8_t>& frag, std::size_t num_pixels, int bytes_per_sample, int samples_per_pixel, int planar = 0);
std::vector<uint8_t> encode_rle_frame(const uint8_t* raw_pixels, std::size_t num_pixels, int bytes_per_sample, int samples_per_pixel, int planar = 0);

// JPEG 2000 / HTJ2K codec helpers (OpenJPEG; optional at build time)
struct J2kFrameInfo {
  int width = 0;
  int height = 0;
  int components = 0;
  int precision = 0;
  int color_space = 0;      // OPJ_COLOR_SPACE as an int, 0 when unknown
  bool is_signed = false;
  bool sign_shifted = false; // codestream sign disagreed with PixelRepresentation
};

bool openjpeg_available();
bool openjpeg_has_htj2k();
std::string openjpeg_version();
bool is_j2k_transfer_syntax(const std::string& ts);
bool is_htj2k_transfer_syntax(const std::string& ts);

// Decodes one JPEG 2000 / HTJ2K codestream and appends the frame to `out` as
// pixel-interleaved little-endian samples of `bits_allocated` bits. Raises an
// R error (never returns) when OpenJPEG is absent or the codestream is bad.
J2kFrameInfo decode_j2k_frame_bytes(const uint8_t* data, std::size_t len,
                                    int bits_allocated,
                                    int pixel_representation,
                                    std::vector<uint8_t>& out);

// How one frame should be JPEG 2000 compressed. OpenJPEG has no HTJ2K
// encoder, so this covers .4.90 (lossless) and .4.91 (lossy) only.
struct J2kEncodeSpec {
  int width = 0;
  int height = 0;
  int samples = 1;
  int bits_allocated = 16;
  int bits_stored = 16;
  int high_bit = 15;
  int pixel_representation = 0;
  bool planar = false;   // source is plane-interleaved (PlanarConfiguration 1)
  bool lossless = true;
  bool use_mct = false;  // apply the multi-component transform (>= 3 samples)
  double rate = 10.0;    // target compression ratio when lossy
};

// Returns one JPEG 2000 codestream for the frame at `data`. Raises an R error
// (never returns) when OpenJPEG is absent or encoding fails.
std::vector<uint8_t> encode_j2k_frame(const uint8_t* data, std::size_t len,
                                      const J2kEncodeSpec& spec);

// UID generator
std::string generate_dicom_uid(const std::string& prefix = "2.25");

} // namespace dicomtk

#endif // RCPP_DCMTK_H
