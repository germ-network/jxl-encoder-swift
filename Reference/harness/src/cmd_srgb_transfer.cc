#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

#include "hwy/highway.h"
#include "lib/jxl/cms/transfer_functions-inl.h"
#include "registry.h"
#include "semantic_dump.h"

namespace harness {
namespace {

// TF_SRGB::DisplayFromEncoded of every byte scaled as the public encoder
// scales 8-bit input (enc_external_image.cc: u8 * (1.0f / 255)).
int RunSrgbTransfer(const std::vector<std::string>& args) {
  if (args.size() != 1 || HWY_TARGET != HWY_NEON) return 2;
  const hwy::HWY_NAMESPACE::ScalableTag<float> d;
  const size_t lanes = hwy::HWY_NAMESPACE::Lanes(d);
  const float scale = 1.0f / 255;
  const jxl::HWY_NAMESPACE::TF_SRGB tf;

  std::vector<int64_t> bits;
  for (size_t byte = 0; byte < 256; ++byte) {
    HWY_ALIGN float in[HWY_MAX_LANES_D(decltype(d))];
    HWY_ALIGN float out[HWY_MAX_LANES_D(decltype(d))];
    for (size_t i = 0; i < lanes; ++i) in[i] = static_cast<float>(byte) * scale;
    hwy::HWY_NAMESPACE::Store(
        tf.DisplayFromEncoded(hwy::HWY_NAMESPACE::Load(d, in)), d, out);
    bits.push_back(static_cast<int64_t>(hwy::BitCastScalar<uint32_t>(out[0])));
  }

  SemanticDumpWriter dump;
  dump.Integers("srgb_transfer.neon_target", {1});
  dump.Integers("srgb_transfer.u8", bits);
  FILE* file = std::fopen(args[0].c_str(), "w");
  if (file == nullptr) return 1;
  dump.Write(file);
  return std::fclose(file) == 0 ? 0 : 1;
}

const RegisterSubcommand kRegister({"srgb-transfer", "<out.sem>", RunSrgbTransfer});

}  // namespace
}  // namespace harness
