// Prints skcms_Transform outputs for ICC profiles.
//
//   jxl-skcms-goldens <profile.icc>...
//       RGB_fff to XYZD50 RGB_fff: three unit vectors and 84 RGB triples made
//       of skcms_252_random_bytes / 255, printed as float bit patterns.
//
//   jxl-skcms-goldens --rgb888 <profile.icc>...
//       RGB_888 (Unpremul) to XYZD50 RGB_888 (Unpremul): the 252 bytes of
//       skcms_252_random_bytes as 84 pixels, printed as byte values 0..255.
//
// This binary links the pinned skcms and nothing else of libjxl, built without
// floating-point contraction, so the scalar arithmetic is what a build without
// fused multiply-add computes. Profiles are parsed as libjxl parses them
// (A2B0 before A2B1).
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include "skcms.h"
#include "src/skcms_internals.h"

namespace {

uint32_t Bits(float value) {
  uint32_t bits;
  std::memcpy(&bits, &value, sizeof bits);
  return bits;
}

bool ParseProfile(const char* path, std::vector<char>* storage,
                  skcms_ICCProfile* profile) {
  std::ifstream file(path, std::ios::binary);
  storage->assign((std::istreambuf_iterator<char>(file)),
                  std::istreambuf_iterator<char>());
  const int priority[] = {0, 1};
  if (!skcms_ParseWithA2BPriority(storage->data(), storage->size(), priority, 2,
                                  profile)) {
    std::fprintf(stderr, "skcms cannot parse %s\n", path);
    return false;
  }
  return true;
}

}  // namespace

int main(int argc, char** argv) {
  const bool rgb888 = argc > 1 && std::string(argv[1]) == "--rgb888";
  const int first_profile = rgb888 ? 2 : 1;

  if (rgb888) {
    const size_t pixels = 84;
    std::printf("{\"inputs\":[");
    for (size_t i = 0; i < 252; ++i) {
      std::printf("%s%u", i ? "," : "", skcms_252_random_bytes[i]);
    }
    std::printf("],\"profiles\":[");
    for (int arg = first_profile; arg < argc; ++arg) {
      std::vector<char> bytes;
      skcms_ICCProfile profile;
      if (!ParseProfile(argv[arg], &bytes, &profile)) return 1;
      std::vector<uint8_t> outputs(252);
      if (!skcms_Transform(skcms_252_random_bytes, skcms_PixelFormat_RGB_888,
                           skcms_AlphaFormat_Unpremul, &profile, outputs.data(),
                           skcms_PixelFormat_RGB_888, skcms_AlphaFormat_Unpremul,
                           skcms_XYZD50_profile(), pixels)) {
        std::fprintf(stderr, "skcms cannot transform %s\n", argv[arg]);
        return 1;
      }
      std::printf("%s[", arg > first_profile ? "," : "");
      for (size_t i = 0; i < outputs.size(); ++i) {
        std::printf("%s%u", i ? "," : "", outputs[i]);
      }
      std::printf("]");
    }
    std::printf("]}\n");
    return 0;
  }

  std::vector<float> inputs = {1, 0, 0, 0, 1, 0, 0, 0, 1};
  for (int i = 0; i < 252; ++i) {
    inputs.push_back(skcms_252_random_bytes[i] / 255.0f);
  }
  const size_t pixels = inputs.size() / 3;

  std::printf("{\"inputs\":[");
  for (size_t i = 0; i < inputs.size(); ++i) {
    std::printf("%s%u", i ? "," : "", Bits(inputs[i]));
  }
  std::printf("],\"profiles\":[");
  for (int arg = first_profile; arg < argc; ++arg) {
    std::vector<char> bytes;
    skcms_ICCProfile profile;
    if (!ParseProfile(argv[arg], &bytes, &profile)) return 1;
    std::vector<float> outputs(inputs.size());
    if (!skcms_Transform(inputs.data(), skcms_PixelFormat_RGB_fff,
                         skcms_AlphaFormat_Opaque, &profile, outputs.data(),
                         skcms_PixelFormat_RGB_fff, skcms_AlphaFormat_Opaque,
                         skcms_XYZD50_profile(), pixels)) {
      std::fprintf(stderr, "skcms cannot transform %s\n", argv[arg]);
      return 1;
    }
    std::printf("%s[", arg > first_profile ? "," : "");
    for (size_t i = 0; i < outputs.size(); ++i) {
      std::printf("%s%u", i ? "," : "", Bits(outputs[i]));
    }
    std::printf("]");
  }
  std::printf("]}\n");
  return 0;
}
