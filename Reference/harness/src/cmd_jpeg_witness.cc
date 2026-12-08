#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <vector>

#include "decoded_frame.h"
#include "lib/jxl/ac_strategy.h"
#include "lib/jxl/compressed_dc.h"
#include "lib/jxl/dec_ans.h"
#include "lib/jxl/enc_entropy_coder.h"
#include "lib/jxl/headers.h"
#include "lib/jxl/icc_codec_common.h"
#include "lib/jxl/jpeg/enc_jpeg_data.h"
#include "lib/jxl/jpeg/enc_jpeg_data_reader.h"
#include "lib/jxl/memory_manager_internal.h"
#include "lib/jxl/modular/transform/transform.h"
#include "registry.h"

namespace harness {
namespace {

std::vector<uint8_t> Read(const std::string& path) {
  std::ifstream file(path, std::ios::binary);
  return {std::istreambuf_iterator<char>(file), {}};
}

constexpr char kIccProfileTag[] = "ICC_PROFILE";

bool IsICCApp(const std::vector<uint8_t>& app) {
  return app.size() >= 3 + sizeof(kIccProfileTag) &&
         app[0] == jxl::jpeg::kApp2 &&
         std::equal(kIccProfileTag, kIccProfileTag + sizeof(kIccProfileTag),
                    app.begin() + 3);
}

bool HasICCProfileTag(const jxl::jpeg::JPEGData& jpeg) {
  return std::any_of(jpeg.app_data.begin(), jpeg.app_data.end(), IsICCApp);
}

// Concatenates the APP2 chunk payloads in marker order; the witness inputs
// carry ordered chunks, which is all ParseChunkedMarker (enc_jpeg_data.cc)
// accepts too.
std::vector<uint8_t> SourceICC(const jxl::jpeg::JPEGData& jpeg) {
  constexpr size_t kPayload = 3 + sizeof(kIccProfileTag) + 2;
  std::vector<uint8_t> icc;
  for (const auto& app : jpeg.app_data) {
    if (IsICCApp(app) && app.size() >= kPayload) {
      icc.insert(icc.end(), app.begin() + kPayload, app.end());
    }
  }
  return icc;
}

// Re-reads the header up to the coded ICC and decodes its histograms as
// ICCReader::Init does (icc_codec.cc:339-351), whose ANSCode is private.
jxl::Status CodedICCUsesLZ77(const std::vector<uint8_t>& bytes, bool* enabled) {
  JxlMemoryManager manager;
  JXL_RETURN_IF_ERROR(jxl::MemoryManagerInit(&manager, nullptr));
  jxl::Status closed = true;
  {
    jxl::BitReader reader(jxl::Bytes(bytes.data(), bytes.size()));
    jxl::BitReaderScopedCloser closer(reader, closed);
    if (reader.ReadFixedBits<16>() != 0x0AFF) return false;
    jxl::CodecMetadata metadata;
    JXL_RETURN_IF_ERROR(jxl::ReadSizeHeader(&reader, &metadata.size));
    JXL_RETURN_IF_ERROR(jxl::ReadImageMetadata(&reader, &metadata.m));
    metadata.transform_data.nonserialized_xyb_encoded = metadata.m.xyb_encoded;
    JXL_RETURN_IF_ERROR(jxl::Bundle::Read(&reader, &metadata.transform_data));
    if (!metadata.m.color_encoding.WantICC()) return false;
    jxl::U64Coder::Read(&reader);
    jxl::ANSCode code;
    std::vector<uint8_t> context_map;
    JXL_RETURN_IF_ERROR(jxl::DecodeHistograms(
        &manager, &reader, jxl::kNumICCContexts, &code, &context_map));
    *enabled = code.lz77.enabled;
  }
  return closed;
}

bool SameCoefficients(const jxl::jpeg::JPEGData& source,
                      const jxl::jpeg::JPEGData& decoded) {
  if (source.width != decoded.width || source.height != decoded.height ||
      source.components.size() != decoded.components.size()) {
    std::fprintf(stderr, "jpeg-witness: dimensions or component count differ\n");
    return false;
  }
  for (size_t i = 0; i < source.components.size(); ++i) {
    const auto& a = source.components[i];
    const auto& b = decoded.components[i];
    if (a.id != b.id || a.h_samp_factor != b.h_samp_factor ||
        a.v_samp_factor != b.v_samp_factor ||
        a.width_in_blocks != b.width_in_blocks ||
        a.height_in_blocks != b.height_in_blocks ||
        a.coeffs.size() != b.coeffs.size()) {
      std::fprintf(stderr, "jpeg-witness: component %zu geometry differs\n", i);
      return false;
    }
    if (a.quant_idx >= source.quant.size() || b.quant_idx >= decoded.quant.size() ||
        source.quant[a.quant_idx].values != decoded.quant[b.quant_idx].values) {
      std::fprintf(stderr, "jpeg-witness: component %zu quantization differs\n", i);
      return false;
    }
    for (size_t k = 0; k < a.coeffs.size(); ++k) {
      if (a.coeffs[k] != b.coeffs[k]) {
        std::fprintf(stderr,
                     "jpeg-witness: component %zu block %zu coefficient %zu "
                     "source %d decoded %d\n",
                     i, k / 64, k % 64, static_cast<int>(a.coeffs[k]),
                     static_cast<int>(b.coeffs[k]));
        return false;
      }
    }
  }
  return true;
}

jxl::jpeg::JPEGData CoefficientShell(const jxl::jpeg::JPEGData& source) {
  jxl::jpeg::JPEGData shell;
  shell.components.resize(source.components.size());
  for (size_t i = 0; i < source.components.size(); ++i) {
    shell.components[i].id = source.components[i].id;
    shell.components[i].quant_idx = source.components[i].quant_idx;
  }
  uint32_t max_quant_idx = 0;
  for (const auto& component : source.components) {
    max_quant_idx = std::max(max_quant_idx, component.quant_idx);
  }
  shell.quant.resize(source.components.empty() ? 0 : max_quant_idx + 1);
  return shell;
}

void DumpColorCorrelationMap(const DecodedFrame& frame,
                             SemanticDumpWriter* out) {
  const auto& cmap = frame.state->shared->cmap;
  std::vector<int64_t> ytox;
  std::vector<int64_t> ytob;
  for (size_t y = 0; y < cmap.ytox_map.ysize(); ++y) {
    for (size_t x = 0; x < cmap.ytox_map.xsize(); ++x) {
      ytox.push_back(cmap.ytox_map.ConstRow(y)[x]);
      ytob.push_back(cmap.ytob_map.ConstRow(y)[x]);
    }
  }
  out->Integers("jpeg_cfl.map_size",
                {static_cast<int64_t>(cmap.ytox_map.xsize()),
                 static_cast<int64_t>(cmap.ytox_map.ysize())});
  out->Integers("jpeg_cfl.ytox_map", ytox);
  out->Integers("jpeg_cfl.ytob_map", ytob);
}

jxl::Status Witness(const std::string& jpeg_path, const std::string& jxl_path,
                    SemanticDumpWriter* out) {
  const auto jpeg_bytes = Read(jpeg_path);
  const auto jxl_bytes = Read(jxl_path);
  if (jpeg_bytes.empty() || jxl_bytes.empty()) return false;

  jxl::jpeg::JPEGData jpeg;
  JXL_RETURN_IF_ERROR(jxl::jpeg::ReadJpeg(
      jpeg_bytes.data(), jpeg_bytes.size(), jxl::jpeg::JpegReadMode::kReadAll,
      &jpeg));
  DecodedFrame frame;
  jxl::jpeg::JPEGData decoded_jpeg = CoefficientShell(jpeg);
  if (!DecodeFirstFrame(jxl_bytes, &frame, false, &decoded_jpeg)) return false;
  if (!SameCoefficients(jpeg, decoded_jpeg)) {
    std::fprintf(stderr, "jpeg-witness: reconstructed coefficients differ\n");
    return false;
  }
  if (frame.header.encoding != jxl::FrameEncoding::kVarDCT ||
      frame.header.passes.num_passes != 1 || frame.state->used_acs != 1) {
    std::fprintf(stderr, "jpeg-witness: unsupported frame configuration\n");
    return false;
  }

  const auto source_icc = SourceICC(jpeg);
  const bool profiled = jpeg.components.size() == 3 && !source_icc.empty();
  if (profiled) {
    const auto& color = frame.metadata.m.color_encoding;
    bool lz77 = false;
    if (!color.WantICC() || color.ICC() != source_icc ||
        frame.metadata.m.xyb_encoded ||
        !CodedICCUsesLZ77(jxl_bytes, &lz77)) {
      std::fprintf(stderr, "jpeg-witness: decoded ICC profile differs\n");
      return false;
    }
    out->Integers("jpeg_icc.want_icc", {1});
    out->Integers("jpeg_icc.exact_bytes", {1});
    out->Integers("jpeg_icc.size", {static_cast<int64_t>(source_icc.size())});
    out->Integers("jpeg_icc.coefficients_exact", {1});
    out->Integers("jpeg_icc.quantizers_exact", {1});
    out->Integers("jpeg_icc.lz77_enabled", {lz77 ? 1 : 0});
  }

  const auto dim = frame.header.ToFrameDimensions();
  if (jpeg.width != static_cast<int>(frame.header.default_xsize()) ||
      jpeg.height != static_cast<int>(frame.header.default_ysize())) {
    std::fprintf(stderr, "jpeg-witness: source/reference dimensions differ\n");
    return false;
  }
  jxl::ColorTransform source_transform;
  JXL_RETURN_IF_ERROR(
      jxl::jpeg::SetColorTransformFromJpegData(jpeg, &source_transform));
  const bool source_is_rgb = source_transform == jxl::ColorTransform::kNone;
  if (source_is_rgb) {
    if (jpeg.components.size() != 3 ||
        frame.header.color_transform != jxl::ColorTransform::kNone ||
        (!profiled && !frame.metadata.m.color_encoding.IsSRGB()) ||
        frame.metadata.m.xyb_encoded ||
        (frame.header.flags & jxl::FrameHeader::kSkipAdaptiveDCSmoothing) == 0) {
      std::fprintf(stderr, "jpeg-witness: RGB frame signaling differs\n");
      return false;
    }
    for (const auto& component : jpeg.components) {
      if (component.h_samp_factor != 1 || component.v_samp_factor != 1) {
        std::fprintf(stderr, "jpeg-witness: RGB source is subsampled\n");
        return false;
      }
    }
    out->Integers("jpeg_rgb.source_is_rgb", {1});
    out->Integers("jpeg_rgb.no_color_transform", {1});
    if (!profiled) out->Integers("jpeg_rgb.srgb_metadata", {1});
    out->Integers("jpeg_rgb.sampling_444", {1});
    out->Integers("jpeg_rgb.skip_smoothing", {1});
    out->Integers("jpeg_rgb.coefficients_exact", {1});
    out->Integers("jpeg_rgb.quantizers_exact", {1});
  }
  if (jpeg.components.size() == 1) {
    const bool has_icc_profile_tag = HasICCProfileTag(jpeg);
    if (!has_icc_profile_tag) {
      const auto& color = frame.metadata.m.color_encoding;
      if (!color.IsGray() || !color.IsSRGB() || color.WantICC() ||
          color.GetRenderingIntent() !=
              jxl::cms::RenderingIntent::kRelative ||
          color.HasPrimaries() || frame.metadata.m.xyb_encoded ||
          frame.header.color_transform != jxl::ColorTransform::kYCbCr) {
        std::fprintf(stderr, "jpeg-witness: grayscale frame signaling differs\n");
        return false;
      }
    }
    jxl::YCbCrChromaSubsampling source_sampling;
    JXL_RETURN_IF_ERROR(
        jxl::jpeg::SetChromaSubsamplingFromJpegData(jpeg, &source_sampling));
    for (size_t c = 0; c < 3; ++c) {
      if (source_sampling.HShift(c) != frame.header.chroma_subsampling.HShift(c) ||
          source_sampling.VShift(c) != frame.header.chroma_subsampling.VShift(c)) {
        std::fprintf(stderr, "jpeg-witness: grayscale sampling differs\n");
        return false;
      }
    }
    DumpColorCorrelationMap(frame, out);
    if (!has_icc_profile_tag) {
      out->Integers("jpeg_gray.signaling", {1, 1, 1, 1, 1, 1, 1, 1});
    }
    out->Integers("jpeg_context.reconstructed_coefficients_exact", {1});
    out->Integers("jpeg_context.size",
                  {static_cast<int64_t>(dim.xsize_blocks),
                   static_cast<int64_t>(dim.ysize_blocks)});
    return true;
  }
  if (jpeg.components.size() != 3 ||
      frame.header.color_transform != source_transform) {
    std::fprintf(stderr, "jpeg-witness: unsupported frame configuration\n");
    return false;
  }
  jxl::YCbCrChromaSubsampling source_sampling;
  JXL_RETURN_IF_ERROR(
      jxl::jpeg::SetChromaSubsamplingFromJpegData(jpeg, &source_sampling));
  const auto cs = frame.header.chroma_subsampling;
  for (size_t c = 0; c < 3; ++c) {
    if (source_sampling.HShift(c) != cs.HShift(c) ||
        source_sampling.VShift(c) != cs.VShift(c)) {
      std::fprintf(stderr, "jpeg-witness: source/reference sampling differs\n");
      return false;
    }
  }

  bool has_subsampling = false;
  for (size_t c = 0; c < 3; ++c) {
    has_subsampling |= source_sampling.HShift(c) != 0 ||
                       source_sampling.VShift(c) != 0;
  }
  if (!source_is_rgb && !has_subsampling) {
    DumpColorCorrelationMap(frame, out);
    out->Integers("jpeg_context.reconstructed_coefficients_exact", {1});
    return true;
  }

  const auto& shared = *frame.state->shared;
  const auto& block_map = shared.block_ctx_map;
  if (source_is_rgb) {
    std::vector<int64_t> thresholds(block_map.dc_thresholds[1].begin(),
                                    block_map.dc_thresholds[1].end());
    out->Integers("jpeg_rgb.green_thresholds", thresholds);
    bool bucket_changes_ac_context = false;
    const auto& green = jpeg.components[1];
    const int offset = 1024 / jpeg.quant[green.quant_idx].values[0];
    for (size_t block = 0; block < green.coeffs.size() / 64; ++block) {
      const auto* coefficients = &green.coeffs[block * 64];
      if (std::all_of(coefficients + 1, coefficients + 64,
                      [](int16_t value) { return value == 0; })) {
        continue;
      }
      const int raw_dc = coefficients[0];
      const int coded_dc = raw_dc + offset;
      const int raw_bucket = std::count_if(
          thresholds.begin(), thresholds.end(),
          [raw_dc](int threshold) { return raw_dc > threshold; });
      const int coded_bucket = std::count_if(
          thresholds.begin(), thresholds.end(),
          [coded_dc](int threshold) { return coded_dc > threshold; });
      const size_t actual_context = block_map.Context(coded_bucket, 1, 0, 1);
      const size_t missing_shift_context =
          block_map.Context(raw_bucket, 1, 0, 1);
      bucket_changes_ac_context = actual_context != missing_shift_context;
      if (bucket_changes_ac_context) break;
    }
    out->Integers("jpeg_rgb.ac_bucket_context_changes", {
        bucket_changes_ac_context ? 1 : 0});
  }
  DumpColorCorrelationMap(frame, out);
  if (!block_map.dc_thresholds[0].empty() ||
      !block_map.dc_thresholds[2].empty() ||
      !block_map.qf_thresholds.empty() || block_map.num_dc_ctxs < 2 ||
      block_map.ctx_map.size() != 3 * jxl::kNumOrders * block_map.num_dc_ctxs) {
    out->Integers("jpeg_context.reconstructed_coefficients_exact", {1});
    return true;
  }
  for (size_t y = 0; y < dim.ysize_blocks; ++y) {
    for (size_t x = 0; x < dim.xsize_blocks; ++x) {
      if (shared.ac_strategy.ConstRow(y)[x].Strategy() != jxl::AcStrategyType::DCT ||
          !shared.ac_strategy.ConstRow(y)[x].IsFirstBlock() ||
          shared.raw_quant_field.ConstRow(y)[x] != 1) {
        std::fprintf(stderr, "jpeg-witness: DCT8 or quant-field guard failed\n");
        return false;
      }
    }
  }

  JxlMemoryManager memory_manager;
  JXL_RETURN_IF_ERROR(jxl::MemoryManagerInit(&memory_manager, nullptr));
  JXL_ASSIGN_OR_RETURN(
      auto input, jxl::Image::Create(&memory_manager, dim.xsize_blocks,
                                     dim.ysize_blocks, 16, 3));
  std::vector<int32_t> ac[3];
  float max_roundtrip_error = 0;
  float max_roundtrip_bound = 0.015687f;
  for (size_t c = 0; c < 3; ++c) {
    const size_t jpeg_component = source_is_rgb ? c : c < 2 ? c ^ 1 : c;
    const auto& component = jpeg.components[jpeg_component];
    const int dc_offset = source_is_rgb
                              ? 1024 / jpeg.quant[component.quant_idx].values[0]
                              : 0;
    const float inverse_dc_step =
        1.0f / (2040.0f / jpeg.quant[component.quant_idx].values[0]);
    const int max_abs_coded_dc =
        std::max(std::abs(-1024 + dc_offset), std::abs(1023 + dc_offset));
    max_roundtrip_bound = std::max(
        max_roundtrip_bound, 0.015687f * max_abs_coded_dc / 1023.0f);
    for (int dc = -1024; dc <= 1023; ++dc) {
      const int coded_dc = dc + dc_offset;
      const float fdc = static_cast<float>(coded_dc) * inverse_dc_step;
      const float stored_dc = fdc * shared.quantizer.GetInvDcStep(c);
      max_roundtrip_error =
          std::max(max_roundtrip_error, std::abs(stored_dc - coded_dc));
      if (std::round(stored_dc) != coded_dc) {
        std::fprintf(stderr, "jpeg-witness: DC roundtrip failed\n");
        return false;
      }
    }
    const size_t width = dim.xsize_blocks >> cs.HShift(c);
    const size_t height = dim.ysize_blocks >> cs.VShift(c);
    JXL_ASSIGN_OR_RETURN(
        input.channel[jpeg_component],
        jxl::Channel::Create(&memory_manager, width, height, cs.HShift(c),
                             cs.VShift(c)));
    if (component.width_in_blocks != width ||
        component.height_in_blocks != height ||
        component.coeffs.size() != width * height * 64) {
      std::fprintf(stderr, "jpeg-witness: parsed JPEG component geometry differs\n");
      return false;
    }
    ac[c].resize(width * height * 64);
    for (size_t y = 0; y < height; ++y) {
      for (size_t x = 0; x < width; ++x) {
        const auto* block = &component.coeffs[(y * width + x) * 64];
        if (block[0] < -1024 || block[0] > 1023) {
          std::fprintf(stderr, "jpeg-witness: parsed DC coefficient is out of range\n");
          return false;
        }
        int32_t coded_dc = block[0];
        if (source_is_rgb) {
          coded_dc += 1024 / jpeg.quant[component.quant_idx].values[0];
        }
        input.channel[jpeg_component].Row(y)[x] = coded_dc;
        for (size_t ky = 0; ky < 8; ++ky) {
          for (size_t kx = 0; kx < 8; ++kx) {
            ac[c][(y * width + x) * 64 + kx * 8 + ky] =
                block[ky * 8 + kx];
          }
        }
      }
    }
  }
  if (max_roundtrip_error > max_roundtrip_bound) {
    std::fprintf(stderr, "jpeg-witness: DC roundtrip exceeds bound: %.9g\n",
                 max_roundtrip_error);
    return false;
  }

  JXL_ASSIGN_OR_RETURN(auto dc, jxl::Image3F::Create(
                                    &memory_manager, dim.xsize_blocks,
                                    dim.ysize_blocks));
  JXL_ASSIGN_OR_RETURN(auto qdc, jxl::ImageB::Create(
                                     &memory_manager, dim.xsize_blocks,
                                     dim.ysize_blocks));
  const float dc_factors[3] = {1, 1, 1};
  const float cfl_factors[3] = {0, 0, 0};
  jxl::DequantDC(jxl::Rect(0, 0, dim.xsize_blocks, dim.ysize_blocks), &dc,
                 &qdc, input, dc_factors, 1, cfl_factors, cs, block_map);

  std::vector<int64_t> buckets;
  buckets.reserve(dim.xsize_blocks * dim.ysize_blocks);
  for (size_t y = 0; y < dim.ysize_blocks; ++y) {
    for (size_t x = 0; x < dim.xsize_blocks; ++x) {
      buckets.push_back(qdc.ConstRow(y)[x]);
    }
  }
  size_t distinguishing = 0;
  size_t threshold_equalities = 0;
  for (size_t y = 0; y < dim.ysize_blocks; ++y) {
    for (size_t x = 0; x < dim.xsize_blocks; ++x) {
      for (size_t c : {0u, 2u}) {
        if ((x >> cs.HShift(c)) << cs.HShift(c) != x ||
            (y >> cs.VShift(c)) << cs.VShift(c) != y) {
          continue;
        }
        const size_t correct = block_map.Context(qdc.ConstRow(y)[x], 1, 0, c);
        const size_t wrong = block_map.Context(
            qdc.ConstRow(y >> cs.VShift(c))[x >> cs.HShift(c)], 1, 0, c);
        distinguishing += correct != wrong;
      }
      for (int threshold : block_map.dc_thresholds[1]) {
        threshold_equalities +=
            input.channel[0].Row(y >> cs.VShift(1))[x >> cs.HShift(1)] ==
            threshold;
      }
    }
  }

  out->Integers("jpeg_context.size", {static_cast<int64_t>(dim.xsize_blocks),
                                       static_cast<int64_t>(dim.ysize_blocks)});
  out->Integers("jpeg_context.reconstructed_coefficients_exact", {1});
  out->Integers("jpeg_context.group_count",
                {static_cast<int64_t>(dim.num_groups)});
  out->Integers("jpeg_context.buckets", buckets);
  out->Integers("jpeg_context.bucket_count",
                {static_cast<int64_t>(block_map.num_dc_ctxs)});
  out->Integers("jpeg_context.distinguishing_chroma_positions",
                {static_cast<int64_t>(distinguishing)});
  out->Integers("jpeg_context.threshold_equalities",
                {static_cast<int64_t>(threshold_equalities)});

  for (size_t group = 0; group < dim.num_groups; ++group) {
    const auto rect = dim.BlockGroupRect(group);
    std::vector<int32_t> group_ac[3];
    for (size_t c = 0; c < 3; ++c) {
      const size_t width = dim.xsize_blocks >> cs.HShift(c);
      const size_t group_width = rect.xsize() >> cs.HShift(c);
      const size_t group_height = rect.ysize() >> cs.VShift(c);
      const size_t x0 = rect.x0() >> cs.HShift(c);
      const size_t y0 = rect.y0() >> cs.VShift(c);
      for (size_t y = 0; y < group_height; ++y) {
        for (size_t x = 0; x < group_width; ++x) {
          const auto begin = ac[c].begin() + ((y0 + y) * width + x0 + x) * 64;
          group_ac[c].insert(group_ac[c].end(), begin, begin + 64);
        }
      }
    }
    JXL_ASSIGN_OR_RETURN(auto tmp, jxl::Image3I::Create(
                                       &memory_manager, rect.xsize(),
                                       rect.ysize()));
    const int32_t* rows[3] = {group_ac[0].data(), group_ac[1].data(),
                              group_ac[2].data()};
    std::vector<jxl::Token> tokens;
    JXL_RETURN_IF_ERROR(jxl::TokenizeCoefficients(
        shared.coeff_orders.data(), rect, rows, shared.ac_strategy, cs, &tmp,
        &tokens, qdc, shared.raw_quant_field, block_map));
    const std::string prefix = "jpeg_context.g" + std::to_string(group);
    out->Integers(prefix + ".geometry",
                  {static_cast<int64_t>(group), 0,
                   static_cast<int64_t>(rect.x0()),
                   static_cast<int64_t>(rect.y0()),
                   static_cast<int64_t>(rect.xsize()),
                   static_cast<int64_t>(rect.ysize())});
    out->Integers(prefix + ".token_count",
                  {static_cast<int64_t>(tokens.size())});
    std::vector<int64_t> values;
    values.reserve(tokens.size() * 2);
    for (const auto& token : tokens) {
      values.push_back(token.context);
      values.push_back(token.value);
    }
    out->Integers(prefix + ".tokens", values);
  }
  return true;
}

int RunJpegWitness(const std::vector<std::string>& args) {
  if (args.size() != 2) return 2;
  SemanticDumpWriter out;
  if (!Witness(args[0], args[1], &out)) {
    std::fprintf(stderr, "jpeg-witness: unsupported input or witness failed\n");
    return 1;
  }
  out.Write(stdout);
  return std::ferror(stdout) ? 1 : 0;
}

const RegisterSubcommand kRegister(
    {"jpeg-witness", "<input.jpg> <reference.jxl>", RunJpegWitness});

}  // namespace
}  // namespace harness
