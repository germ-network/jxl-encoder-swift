// Oracle and profile synthesizer for ICC transfer-function detection.
//
//   jxl-icc-detect detect <profile.icc>
//       Calls JxlGetDefaultCms()->set_fields_from_icc, reconstructs the
//       DetectTransferFunction candidate sequence via MaybeCreateProfile,
//       verifies skcms_ApproximatelyEqualProfiles matches the oracle verdict,
//       and prints a JSON summary to stdout.
//
//   jxl-icc-detect create <out.icc> <rgb|gray> <d65|e|dci> <srgb|2100|p3|none> <709|linear|srgb|pq|dci|hlg>
//       Writes MaybeCreateProfile bytes for the specified ColorEncoding.

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include "jxl/cms.h"
#include "jxl/cms_interface.h"
#include "jxl/color_encoding.h"
#include "lib/jxl/cms/color_encoding_cms.h"
#include "lib/jxl/cms/jxl_cms_internal.h"
#include "skcms.h"
#include "src/skcms_internals.h"

namespace {

std::string Base64Encode(const std::vector<uint8_t>& data) {
  static constexpr char kTable[] =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::string out;
  out.reserve(((data.size() + 2) / 3) * 4);
  for (size_t i = 0; i < data.size(); i += 3) {
    uint32_t v = static_cast<uint32_t>(data[i]) << 16;
    if (i + 1 < data.size()) v |= static_cast<uint32_t>(data[i + 1]) << 8;
    if (i + 2 < data.size()) v |= static_cast<uint32_t>(data[i + 2]);
    out.push_back(kTable[(v >> 18) & 0x3F]);
    out.push_back(kTable[(v >> 12) & 0x3F]);
    out.push_back(i + 1 < data.size() ? kTable[(v >> 6) & 0x3F] : '=');
    out.push_back(i + 2 < data.size() ? kTable[v & 0x3F] : '=');
  }
  return out;
}

const char* TransferFunctionName(JxlTransferFunction tf) {
  switch (tf) {
    case JXL_TRANSFER_FUNCTION_709:
      return "bt709";
    case JXL_TRANSFER_FUNCTION_UNKNOWN:
      return "unknown";
    case JXL_TRANSFER_FUNCTION_LINEAR:
      return "linear";
    case JXL_TRANSFER_FUNCTION_SRGB:
      return "sRGB";
    case JXL_TRANSFER_FUNCTION_PQ:
      return "pq";
    case JXL_TRANSFER_FUNCTION_DCI:
      return "dci";
    case JXL_TRANSFER_FUNCTION_HLG:
      return "hlg";
    case JXL_TRANSFER_FUNCTION_GAMMA:
      return "gamma";
  }
  return "invalid";
}

bool WouldApplyCICP(const skcms_ICCProfile& profile) {
  if (!profile.has_CICP) return false;
  if (profile.CICP.matrix_coefficients != 0) return false;
  if (profile.CICP.video_full_range_flag != 1) return false;
  const uint8_t tc = profile.CICP.transfer_characteristics;
  const bool known_tf =
      (tc == 1 || tc == 8 || tc == 13 || tc == 16 || tc == 17 || tc == 18);
  const uint8_t cp = profile.CICP.color_primaries;
  const bool known_cp = (cp == 1 || cp == 9 || cp == 11 || cp == 12);
  return known_tf && known_cp;
}

int MaxByteDiff(const skcms_ICCProfile& a, const skcms_ICCProfile& b) {
  if (a.data_color_space == skcms_Signature_CMYK ||
      b.data_color_space == skcms_Signature_CMYK) {
    return -1;
  }
  uint8_t dst_a[252];
  uint8_t dst_b[252];
  if (!skcms_Transform(skcms_252_random_bytes, skcms_PixelFormat_RGB_888,
                       skcms_AlphaFormat_Unpremul, &a, dst_a,
                       skcms_PixelFormat_RGB_888, skcms_AlphaFormat_Unpremul,
                       skcms_XYZD50_profile(), 84)) {
    return -1;
  }
  if (!skcms_Transform(skcms_252_random_bytes, skcms_PixelFormat_RGB_888,
                       skcms_AlphaFormat_Unpremul, &b, dst_b,
                       skcms_PixelFormat_RGB_888, skcms_AlphaFormat_Unpremul,
                       skcms_XYZD50_profile(), 84)) {
    return -1;
  }
  int max_diff = 0;
  for (size_t i = 0; i < 252; ++i) {
    const int d = std::abs(static_cast<int>(dst_a[i]) - static_cast<int>(dst_b[i]));
    if (d > max_diff) max_diff = d;
  }
  return max_diff;
}

struct CandidateRecord {
  JxlTransferFunction tf;
  double gamma;
  bool precheck;
  bool matched;
  int max_byte_diff;
  std::vector<uint8_t> icc;
};

int RunDetect(const char* path) {
  std::ifstream file(path, std::ios::binary);
  if (!file) {
    std::fprintf(stderr, "Cannot open %s\n", path);
    return 1;
  }
  const std::vector<uint8_t> icc((std::istreambuf_iterator<char>(file)),
                                 std::istreambuf_iterator<char>());

  const JxlCmsInterface* cms = JxlGetDefaultCms();
  JxlColorEncoding enc{};
  JXL_BOOL cmyk = JXL_FALSE;
  if (!cms->set_fields_from_icc(cms->set_fields_data, icc.data(), icc.size(),
                                &enc, &cmyk)) {
    std::fprintf(stderr, "set_fields_from_icc failed for %s\n", path);
    return 1;
  }

  skcms_ICCProfile profile;
  if (!skcms_Parse(icc.data(), icc.size(), &profile)) {
    std::fprintf(stderr, "skcms_Parse failed for %s\n", path);
    return 1;
  }

  const bool applied_cicp = WouldApplyCICP(profile);
  bool table_fit_used = false;
  bool gamma_from_table_fit = false;
  std::vector<CandidateRecord> candidates;

  bool have_match = false;
  JxlTransferFunction first_match_tf = JXL_TRANSFER_FUNCTION_UNKNOWN;
  double first_match_gamma = 0.0;

  if (!applied_cicp) {
    // Reconstruct DetectTransferFunction's gamma pre-check.
    if (profile.has_trc) {
      const auto is_gamma = [](const skcms_TransferFunction& tf) {
        return tf.a == 1 && tf.b == 0 && tf.d == 0 && tf.e == 0 && tf.f == 0;
      };
      float gamma[3] = {};
      bool fit_used[3] = {false, false, false};
      for (int i = 0; i < 3; ++i) {
        // Deliberately read channel 0's parametric curve for all 3 channels,
        // matching DetectTransferFunction's `profile.trc->parametric`.
        if (profile.trc[i].table_entries == 0 &&
            is_gamma(profile.trc->parametric)) {
          gamma[i] = 1.f / profile.trc->parametric.g;
        } else {
          skcms_TransferFunction approx_tf;
          float max_error = 0.0f;
          if (skcms_ApproximateCurve(&profile.trc[i], &approx_tf, &max_error)) {
            if (is_gamma(approx_tf)) {
              gamma[i] = 1.f / approx_tf.g;
              fit_used[i] = true;
            }
          }
        }
      }
      if (gamma[0] != 0 && std::abs(gamma[0] - gamma[1]) < 1e-4f &&
          std::abs(gamma[1] - gamma[2]) < 1e-4f) {
        jxl::cms::CustomTransferFunction ctf;
        if (ctf.SetGamma(gamma[0])) {
          table_fit_used = fit_used[0] || fit_used[1] || fit_used[2];
          JxlColorEncoding cand = enc;
          if (ctf.have_gamma) {
            cand.transfer_function = JXL_TRANSFER_FUNCTION_GAMMA;
            cand.gamma = ctf.GetGamma();
          } else {
            cand.transfer_function =
                static_cast<JxlTransferFunction>(ctf.GetTransferFunction());
            cand.gamma = 0.0;
          }
          CandidateRecord rec{cand.transfer_function, cand.gamma, true, false,
                              -1, {}};
          if (jxl::MaybeCreateProfile(cand, &rec.icc)) {
            skcms_ICCProfile cand_profile;
            if (skcms_Parse(rec.icc.data(), rec.icc.size(), &cand_profile)) {
              rec.matched =
                  skcms_ApproximatelyEqualProfiles(&cand_profile, &profile);
              rec.max_byte_diff = MaxByteDiff(cand_profile, profile);
              if (rec.matched && !have_match) {
                have_match = true;
                first_match_tf = rec.tf;
                first_match_gamma = rec.gamma;
                if (table_fit_used) gamma_from_table_fit = true;
              }
            }
          }
          candidates.push_back(std::move(rec));
        }
      }
    }

    static constexpr JxlTransferFunction kOrder[] = {
        JXL_TRANSFER_FUNCTION_709,    JXL_TRANSFER_FUNCTION_LINEAR,
        JXL_TRANSFER_FUNCTION_SRGB,   JXL_TRANSFER_FUNCTION_PQ,
        JXL_TRANSFER_FUNCTION_DCI,    JXL_TRANSFER_FUNCTION_HLG,
    };
    for (JxlTransferFunction tf : kOrder) {
      JxlColorEncoding cand = enc;
      cand.transfer_function = tf;
      cand.gamma = 0.0;
      CandidateRecord rec{tf, 0.0, false, false, -1, {}};
      if (jxl::MaybeCreateProfile(cand, &rec.icc)) {
        skcms_ICCProfile cand_profile;
        if (skcms_Parse(rec.icc.data(), rec.icc.size(), &cand_profile)) {
          rec.matched = skcms_ApproximatelyEqualProfiles(&cand_profile, &profile);
          rec.max_byte_diff = MaxByteDiff(cand_profile, profile);
          if (rec.matched && !have_match) {
            have_match = true;
            first_match_tf = rec.tf;
            first_match_gamma = 0.0;
          }
        }
      }
      candidates.push_back(std::move(rec));
    }

    if (first_match_tf != enc.transfer_function ||
        (enc.transfer_function == JXL_TRANSFER_FUNCTION_GAMMA &&
         first_match_gamma != enc.gamma)) {
      std::fprintf(
          stderr,
          "Self-check mismatch for %s: reconstructed (%d, %.17g) != "
          "set_fields_from_icc (%d, %.17g)\n",
          path, static_cast<int>(first_match_tf), first_match_gamma,
          static_cast<int>(enc.transfer_function), enc.gamma);
      return 1;
    }
  }

  std::printf("{");
  std::printf("\"color_space\":%d,", static_cast<int>(enc.color_space));
  std::printf("\"cmyk\":%s,", cmyk ? "true" : "false");
  std::printf("\"rendering_intent\":%d,", static_cast<int>(enc.rendering_intent));
  std::printf("\"applied_cicp\":%s,", applied_cicp ? "true" : "false");
  std::printf("\"white_point\":%d,", static_cast<int>(enc.white_point));
  std::printf("\"white_point_xy\":[%.17g,%.17g],", enc.white_point_xy[0],
              enc.white_point_xy[1]);
  std::printf("\"primaries\":%d,", static_cast<int>(enc.primaries));
  std::printf("\"primaries_red_xy\":[%.17g,%.17g],", enc.primaries_red_xy[0],
              enc.primaries_red_xy[1]);
  std::printf("\"primaries_green_xy\":[%.17g,%.17g],",
              enc.primaries_green_xy[0], enc.primaries_green_xy[1]);
  std::printf("\"primaries_blue_xy\":[%.17g,%.17g],", enc.primaries_blue_xy[0],
              enc.primaries_blue_xy[1]);
  std::printf("\"transfer_function\":%d,",
              static_cast<int>(enc.transfer_function));
  std::printf("\"transfer_function_name\":\"%s\",",
              TransferFunctionName(enc.transfer_function));
  std::printf("\"gamma\":%.17g,", enc.gamma);
  std::printf("\"table_fit_used\":%s,", table_fit_used ? "true" : "false");
  std::printf("\"gamma_from_table_fit\":%s,",
              gamma_from_table_fit ? "true" : "false");
  std::printf("\"candidates\":[");
  for (size_t i = 0; i < candidates.size(); ++i) {
    const auto& c = candidates[i];
    std::printf("%s{", i ? "," : "");
    std::printf("\"tf\":\"%s\",", TransferFunctionName(c.tf));
    std::printf("\"tf_id\":%d,", static_cast<int>(c.tf));
    std::printf("\"gamma\":%.17g,", c.gamma);
    std::printf("\"precheck\":%s,", c.precheck ? "true" : "false");
    std::printf("\"matched\":%s,", c.matched ? "true" : "false");
    std::printf("\"max_byte_diff\":%d,", c.max_byte_diff);
    if (c.icc.empty()) {
      std::printf("\"icc\":null");
    } else {
      std::printf("\"icc\":\"%s\"", Base64Encode(c.icc).c_str());
    }
    std::printf("}");
  }
  std::printf("]}\n");
  return 0;
}

int RunCreate(int argc, char** argv) {
  if (argc != 7) {
    std::fprintf(
        stderr,
        "Usage: jxl-icc-detect create <out.icc> <rgb|gray> <d65|e|dci> "
        "<srgb|2100|p3|none> <709|linear|srgb|pq|dci|hlg>\n");
    return 2;
  }
  const std::string out_path = argv[2];
  const std::string cs_str = argv[3];
  const std::string wp_str = argv[4];
  const std::string pr_str = argv[5];
  const std::string tf_str = argv[6];

  jxl::cms::ColorEncoding ce;
  ce.rendering_intent = jxl::cms::RenderingIntent::kRelative;

  if (cs_str == "rgb") {
    ce.color_space = jxl::cms::ColorSpace::kRGB;
  } else if (cs_str == "gray") {
    ce.color_space = jxl::cms::ColorSpace::kGray;
  } else {
    std::fprintf(stderr, "Unknown color space: %s\n", cs_str.c_str());
    return 2;
  }

  if (wp_str == "d65") {
    ce.white_point = jxl::cms::WhitePoint::kD65;
  } else if (wp_str == "e") {
    ce.white_point = jxl::cms::WhitePoint::kE;
  } else if (wp_str == "dci") {
    ce.white_point = jxl::cms::WhitePoint::kDCI;
  } else {
    std::fprintf(stderr, "Unknown white point: %s\n", wp_str.c_str());
    return 2;
  }

  if (pr_str == "srgb") {
    ce.primaries = jxl::cms::Primaries::kSRGB;
  } else if (pr_str == "2100") {
    ce.primaries = jxl::cms::Primaries::k2100;
  } else if (pr_str == "p3") {
    ce.primaries = jxl::cms::Primaries::kP3;
  } else if (pr_str == "none" && cs_str == "gray") {
    ce.primaries = jxl::cms::Primaries::kSRGB;
  } else {
    std::fprintf(stderr, "Invalid primaries '%s' for '%s'\n", pr_str.c_str(),
                 cs_str.c_str());
    return 2;
  }

  if (tf_str == "709") {
    ce.tf.SetTransferFunction(jxl::cms::TransferFunction::k709);
  } else if (tf_str == "linear") {
    ce.tf.SetTransferFunction(jxl::cms::TransferFunction::kLinear);
  } else if (tf_str == "srgb") {
    ce.tf.SetTransferFunction(jxl::cms::TransferFunction::kSRGB);
  } else if (tf_str == "pq") {
    ce.tf.SetTransferFunction(jxl::cms::TransferFunction::kPQ);
  } else if (tf_str == "dci") {
    ce.tf.SetTransferFunction(jxl::cms::TransferFunction::kDCI);
  } else if (tf_str == "hlg") {
    ce.tf.SetTransferFunction(jxl::cms::TransferFunction::kHLG);
  } else {
    std::fprintf(stderr, "Unknown transfer function: %s\n", tf_str.c_str());
    return 2;
  }

  std::vector<uint8_t> icc;
  if (!jxl::MaybeCreateProfile(ce.ToExternal(), &icc)) {
    std::fprintf(stderr, "MaybeCreateProfile failed\n");
    return 1;
  }
  std::ofstream out(out_path, std::ios::binary);
  if (!out) {
    std::fprintf(stderr, "Cannot write %s\n", out_path.c_str());
    return 1;
  }
  out.write(reinterpret_cast<const char*>(icc.data()),
            static_cast<std::streamsize>(icc.size()));
  if (!out) {
    std::fprintf(stderr, "Write failed for %s\n", out_path.c_str());
    return 1;
  }
  return 0;
}

}  // namespace

int main(int argc, char** argv) {
  if (argc >= 3 && std::string(argv[1]) == "detect") {
    if (argc != 3) {
      std::fprintf(stderr, "Usage: jxl-icc-detect detect <profile.icc>\n");
      return 2;
    }
    return RunDetect(argv[2]);
  }
  if (argc >= 2 && std::string(argv[1]) == "create") {
    return RunCreate(argc, argv);
  }
  std::fprintf(stderr,
               "Usage: jxl-icc-detect <detect <icc> | create <out> ...>\n");
  return 2;
}
