# Out-of-tree reference harness. Builds the pinned libjxl checkout as a
# subproject with its binary dir outside that tree, so pin-check's clean-tree
# check stays green, and links its internal static libraries. No libjxl source
# is patched.
cmake_minimum_required(VERSION 3.16)
project(jxl_reference_harness CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT LIBJXL_DIR)
  message(FATAL_ERROR "LIBJXL_DIR must point at the pinned libjxl checkout")
endif()

# The reference SIMD target is the arm64 NEON baseline: without this, dynamic
# dispatch picks NEON_BF16 on CPUs that have it, and the reference would
# depend on the machine that generated it.
set(JPEGXL_ENABLE_HWY_NEON_BF16 OFF CACHE BOOL "" FORCE)

add_subdirectory("${LIBJXL_DIR}" libjxl EXCLUDE_FROM_ALL)

# Each subcommand and each dump category is its own file that registers itself,
# so lanes adding categories never edit a shared source.
file(GLOB HARNESS_SOURCES CONFIGURE_DEPENDS
  "${CMAKE_CURRENT_SOURCE_DIR}/src/*.cc")

set_source_files_properties(
  "${CMAKE_CURRENT_SOURCE_DIR}/src/capture_modular_tree.cc"
  PROPERTIES COMPILE_OPTIONS "-fno-access-control")

add_executable(jxl-harness ${HARNESS_SOURCES})
target_sources(jxl-harness PRIVATE
  "${LIBJXL_DIR}/lib/jxl/dec_transforms_testonly.cc")
target_include_directories(jxl-harness PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/src"
  "${LIBJXL_DIR}")
target_link_libraries(jxl-harness PRIVATE jxl-internal jxl_cms jxl_threads hwy)

target_compile_definitions(jxl-harness PRIVATE LIBJXL_COMMIT="${LIBJXL_COMMIT}")

add_executable(jxl-ans-histogram-probe
  "${CMAKE_CURRENT_SOURCE_DIR}/ans_histogram_probe.cc"
  "${CMAKE_CURRENT_SOURCE_DIR}/src/semantic_dump.cc")
target_include_directories(jxl-ans-histogram-probe PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/src"
  "${LIBJXL_DIR}")
target_link_libraries(jxl-ans-histogram-probe PRIVATE
  jxl-internal jxl_cms jxl_threads hwy)
target_compile_definitions(jxl-ans-histogram-probe PRIVATE
  LIBJXL_COMMIT="${LIBJXL_COMMIT}")

# skcms_Transform goldens for the ICC lookup-table evaluator. It compiles the
# pinned skcms alone (no jxl_cms, so one skcms per binary) without
# floating-point contraction: libjxl's x86-64 baseline and AVX2 builds do not
# fuse multiply-adds, while its arm64 build does.
set(SKCMS_DIR "${LIBJXL_DIR}/third_party/skcms")
add_executable(jxl-skcms-goldens
  "${CMAKE_CURRENT_SOURCE_DIR}/skcms_goldens.cc"
  "${SKCMS_DIR}/skcms.cc"
  "${SKCMS_DIR}/src/skcms_TransformBaseline.cc")
target_include_directories(jxl-skcms-goldens PRIVATE "${SKCMS_DIR}")
target_compile_options(jxl-skcms-goldens PRIVATE -ffp-contract=off -Wno-psabi)
target_compile_definitions(jxl-skcms-goldens PRIVATE
  SKCMS_DISABLE_HSW SKCMS_DISABLE_SKX)

# ICC transfer-function detection oracle and candidate synthesizer. Links the
# shared jxl_cms (whose embedded skcms symbols are hidden) for
# set_fields_from_icc, and compiles its own baseline skcms with default FP
# contraction to mirror DetectTransferFunction.
add_executable(jxl-icc-detect
  "${CMAKE_CURRENT_SOURCE_DIR}/icc_detect.cc"
  "${SKCMS_DIR}/skcms.cc"
  "${SKCMS_DIR}/src/skcms_TransformBaseline.cc")
target_include_directories(jxl-icc-detect PRIVATE
  "${LIBJXL_DIR}"
  "${SKCMS_DIR}")
target_link_libraries(jxl-icc-detect PRIVATE jxl_cms)
target_compile_options(jxl-icc-detect PRIVATE -Wno-psabi)
target_compile_definitions(jxl-icc-detect PRIVATE
  SKCMS_DISABLE_HSW SKCMS_DISABLE_SKX)
