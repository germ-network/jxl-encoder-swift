#include <cstdio>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>
#include <vector>

#include "lib/jxl/enc_params.h"
#include "lib/jxl/fields.h"
#include "lib/jxl/jpeg/enc_jpeg_data.h"
#include "lib/jxl/memory_manager_internal.h"
#include "registry.h"

namespace harness {
namespace {

// Prints the Fields part of libjxl's jbrd serialization (the bytes before the
// Brotli stream) as hex. EncodeJPEGData types the APP markers in place and
// writes Fields, zero padding and the Brotli stream; the Fields length is
// recovered from the field bit count.
int Run(const std::vector<std::string>& args) {
  if (args.size() != 1) return 2;
  std::ifstream file(args[0], std::ios::binary);
  const std::vector<uint8_t> input{std::istreambuf_iterator<char>(file), {}};
  if (input.empty()) return 2;

  JxlMemoryManager manager;
  if (!jxl::MemoryManagerInit(&manager, nullptr)) return 1;
  auto parsed = jxl::jpeg::ParseJPG(&manager, jxl::Bytes(input));
  if (!parsed.ok()) {
    std::fprintf(stderr, "jpeg-jbrd-fields: ParseJPG refused the input\n");
    return 1;
  }
  const std::unique_ptr<jxl::jpeg::JPEGData> owner = std::move(parsed).value_();
  jxl::jpeg::JPEGData& jpeg = *owner;

  std::vector<uint8_t> bytes;
  jxl::CompressParams cparams;
  if (!jxl::jpeg::EncodeJPEGData(&manager, jpeg, &bytes, cparams)) {
    std::fprintf(stderr, "jpeg-jbrd-fields: EncodeJPEGData refused the input\n");
    return 1;
  }
  size_t extension_bits = 0;
  size_t total_bits = 0;
  if (!jxl::Bundle::CanEncode(jpeg, &extension_bits, &total_bits)) return 1;
  const size_t length = (total_bits + 7) / 8;
  if (length > bytes.size()) return 1;
  for (size_t i = 0; i < length; ++i) std::printf("%02x", bytes[i]);
  std::printf("\n");
  return std::ferror(stdout) ? 1 : 0;
}

const RegisterSubcommand kRegister({"jpeg-jbrd-fields", "<input.jpg>", Run});

}  // namespace
}  // namespace harness
