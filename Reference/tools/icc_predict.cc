// Writes libjxl's PredictICC transform of an ICC profile, the stream
// ICCCodec.predict must reproduce byte for byte.
//
//   icc_predict <in.icc> <out.predicted>

#include <cstdio>
#include <fstream>
#include <iterator>
#include <vector>

#include "lib/jxl/base/status.h"
#include "lib/jxl/memory_manager_internal.h"
#include "lib/jxl/padded_bytes.h"

namespace jxl {
Status PredictICC(const uint8_t* icc, size_t size, PaddedBytes* result);
}

int main(int argc, char** argv) {
  if (argc != 3) {
    std::fprintf(stderr, "usage: icc_predict <in.icc> <out.predicted>\n");
    return 2;
  }
  std::ifstream in(argv[1], std::ios::binary);
  std::vector<uint8_t> icc((std::istreambuf_iterator<char>(in)),
                           std::istreambuf_iterator<char>());
  JxlMemoryManager memory_manager;
  if (!jxl::MemoryManagerInit(&memory_manager, nullptr)) return 1;
  jxl::PaddedBytes out(&memory_manager);
  if (!jxl::PredictICC(icc.data(), icc.size(), &out)) return 1;
  std::ofstream(argv[2], std::ios::binary)
      .write(reinterpret_cast<const char*>(out.data()), out.size());
  std::printf("%zu\n", out.size());
  return 0;
}
