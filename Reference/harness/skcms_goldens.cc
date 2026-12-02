// Prints skcms_Transform outputs (RGB_fff to XYZD50 RGB_fff) for ICC profiles.
//
//   jxl-skcms-goldens <profile.icc>...
//
// One JSON object per run: the float bit patterns of the inputs, then for each
// profile the bit patterns skcms_Transform writes for every input. The inputs
// are the three unit vectors and 84 RGB triples made of skcms_252_random_bytes
// divided by 255.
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

}  // namespace

int main(int argc, char** argv) {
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
  for (int arg = 1; arg < argc; ++arg) {
    std::ifstream file(argv[arg], std::ios::binary);
    const std::vector<char> bytes((std::istreambuf_iterator<char>(file)),
                                  std::istreambuf_iterator<char>());
    const int priority[] = {0, 1};
    skcms_ICCProfile profile;
    if (!skcms_ParseWithA2BPriority(bytes.data(), bytes.size(), priority, 2,
                                    &profile)) {
      std::fprintf(stderr, "skcms cannot parse %s\n", argv[arg]);
      return 1;
    }
    std::vector<float> outputs(inputs.size());
    if (!skcms_Transform(inputs.data(), skcms_PixelFormat_RGB_fff,
                         skcms_AlphaFormat_Opaque, &profile, outputs.data(),
                         skcms_PixelFormat_RGB_fff, skcms_AlphaFormat_Opaque,
                         skcms_XYZD50_profile(), pixels)) {
      std::fprintf(stderr, "skcms cannot transform %s\n", argv[arg]);
      return 1;
    }
    std::printf("%s[", arg > 1 ? "," : "");
    for (size_t i = 0; i < outputs.size(); ++i) {
      std::printf("%s%u", i ? "," : "", Bits(outputs[i]));
    }
    std::printf("]");
  }
  std::printf("]}\n");
  return 0;
}
