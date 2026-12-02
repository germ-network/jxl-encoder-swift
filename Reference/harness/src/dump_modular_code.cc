#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>

#include "decoded_frame.h"
#include "lib/jxl/chroma_from_luma.h"
#include "lib/jxl/dec_ans.h"
#include "lib/jxl/dec_bit_reader.h"
#include "lib/jxl/entropy_coder.h"
#include "lib/jxl/modular/encoding/dec_ma.h"
#include "lib/jxl/modular/encoding/enc_encoding.h"
#include "lib/jxl/modular/encoding/encoding.h"
#include "lib/jxl/modular/modular_image.h"
#include "lib/jxl/quant_weights.h"
#include "lib/jxl/quantizer.h"
#include "registry.h"

namespace harness {
namespace {

void DumpModularCode(const DecodedFrame &frame, SemanticDumpWriter &out) {
  const uint64_t disallowed = jxl::FrameHeader::kPatches |
                              jxl::FrameHeader::kSplines |
                              jxl::FrameHeader::kNoise;
  if (frame.header.flags & disallowed) {
    std::fprintf(stderr,
                 "dump modular_code: patches, splines, or noise not supported\n");
    std::exit(1);
  }
  const LayoutSection *section0 = nullptr;
  for (const auto &section : frame.entropy_layout.sections) {
    if (section.id == 0) {
      section0 = &section;
      break;
    }
  }
  if (!section0) {
    std::fprintf(stderr, "dump modular_code: TOC section 0 not found\n");
    std::exit(1);
  }

  JxlMemoryManager *memory_manager = frame.state->memory_manager();
  jxl::DequantMatrices matrices;
  jxl::Quantizer quantizer(matrices);
  jxl::BlockCtxMap block_ctx_map;
  jxl::ColorCorrelationMap cmap;
  bool has_tree = false;
  jxl::Tree tree;
  jxl::ANSCode code;
  std::vector<uint8_t> context_map;

  {
    jxl::BitReader br(jxl::Bytes(frame.codestream.data() + section0->offset,
                                 section0->size));
    jxl::Status closed = true;
    jxl::BitReaderScopedCloser closer(br, closed);
    if (!matrices.DecodeDC(&br) || !quantizer.Decode(&br) ||
        !jxl::DecodeBlockCtxMap(memory_manager, &br, &block_ctx_map) ||
        !cmap.DecodeDC(&br)) {
      std::fprintf(stderr, "dump modular_code: failed to decode DC global\n");
      std::exit(1);
    }
    has_tree = static_cast<bool>(br.ReadBits(1));
    if (has_tree) {
      const auto &metadata = frame.metadata.m;
      const size_t nb_chans =
          (metadata.color_encoding.IsGray() &&
           frame.header.color_transform == jxl::ColorTransform::kNone)
              ? 1
              : 3;
      const size_t nb_extra = metadata.extra_channel_info.size();
      const jxl::FrameDimensions dim = frame.header.ToFrameDimensions();
      const size_t tree_size_limit =
          std::min(static_cast<size_t>(1) << 22,
                   1024 + dim.xsize * dim.ysize * (nb_chans + nb_extra) / 16);
      if (!jxl::DecodeTree(memory_manager, &br, &tree, tree_size_limit) ||
          !jxl::DecodeHistograms(memory_manager, &br, (tree.size() + 1) / 2,
                                 &code, &context_map)) {
        std::fprintf(stderr,
                     "dump modular_code: failed to decode tree/histograms\n");
        std::exit(1);
      }
    }
    if (!br.AllReadsWithinBounds()) {
      std::fprintf(stderr, "dump modular_code: section 0 read out of bounds\n");
      std::exit(1);
    }
    if (!br.Close() || !closed) {
      std::fprintf(stderr, "dump modular_code: bit reader close failed\n");
      std::exit(1);
    }
  }

  std::vector<int64_t> nodes;
  nodes.reserve(tree.size() * 7);
  for (const auto &node : tree) {
    nodes.insert(nodes.end(),
                 {node.property, node.splitval, node.lchild, node.rchild,
                  static_cast<int64_t>(node.predictor), node.predictor_offset,
                  node.multiplier});
  }
  const auto &captured = frame.entropy_layout;
  if (captured.modular_tree_node_count != 0 || !tree.empty()) {
    if (captured.modular_tree_node_count != tree.size() ||
        captured.modular_tree_nodes != nodes) {
      std::fprintf(
          stderr,
          "dump modular_code: replayed tree differs from CaptureModularTree\n");
      std::exit(1);
    }
  }

  const int64_t histogram_count =
      has_tree ? static_cast<int64_t>(code.use_prefix_code
                                          ? code.huffman_data.size()
                                          : code.uint_config.size())
               : 0;
  out.Integers("modular_code.group_count",
               {static_cast<int64_t>(captured.num_groups)});
  out.Integers("modular_code.dc_group_count",
               {static_cast<int64_t>(captured.num_dc_groups)});
  out.Integers("modular_code.histogram_count", {histogram_count});
  out.Integers("modular_code.tree_node_count",
               {static_cast<int64_t>(tree.size())});
  out.Integers("modular_code.tree_nodes", nodes);

  if (!has_tree) {
    std::fprintf(stderr, "dump modular_code: expected global modular tree\n");
    std::exit(1);
  }

  const auto &encodings = frame.state->shared->matrices.encodings();
  if (!encodings.empty() &&
      encodings[0].mode == jxl::QuantEncoding::kQuantModeRAW &&
      encodings[0].qraw.qtable) {
    const auto &qtable = *encodings[0].qraw.qtable;
    if (qtable.size() != 8 * 8 * 3) {
      std::fprintf(stderr, "dump modular_code: unexpected qtable size\n");
      std::exit(1);
    }
    auto image_or = jxl::Image::Create(memory_manager, 8, 8, 8, 3);
    if (!image_or.ok()) {
      std::fprintf(stderr, "dump modular_code: Image::Create failed\n");
      std::exit(1);
    }
    jxl::Image image = std::move(image_or).value_();
    for (size_t c = 0; c < 3; ++c) {
      for (size_t y = 0; y < 8; ++y) {
        int32_t *row = image.channel[c].Row(y);
        for (size_t x = 0; x < 8; ++x) {
          row[x] = qtable[c * 64 + y * 8 + x];
        }
      }
    }
    jxl::ModularOptions options;
    options.max_chan_size = 8;
    options.predictor = jxl::Predictor::Gradient;
    const size_t stream_id = 1 + 3 * frame.entropy_layout.num_dc_groups;
    jxl::GroupHeader header;
    std::vector<jxl::Token> tokens;
    size_t image_width = 0;
    if (!jxl::ModularCompress(image, options, stream_id, tree, header, tokens,
                              &image_width) ||
        image_width != 8) {
      std::fprintf(stderr, "dump modular_code: ModularCompress failed\n");
      std::exit(1);
    }
    std::vector<int64_t> serialized_tokens;
    serialized_tokens.reserve(tokens.size() * 2);
    for (const auto &token : tokens) {
      serialized_tokens.push_back(token.context);
      serialized_tokens.push_back(token.value);
    }
    out.Integers("quant_table.token_count",
                 {static_cast<int64_t>(tokens.size())});
    out.Integers("quant_table.tokens", serialized_tokens);
  }
}

const RegisterDumpCategory kRegister({"modular_code", DumpModularCode});

}  // namespace
}  // namespace harness
