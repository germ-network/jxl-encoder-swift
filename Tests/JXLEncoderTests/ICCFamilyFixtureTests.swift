import Testing

@testable import JXLEncoder

/// Real profiles from each admitted family, embedded in libjpeg-turbo JPEGs,
/// recompress with the colour signal pinned cjxl writes, and a profile whose
/// lookup table pinned cjxl rejects falls back.
@Suite("ICC families")
struct ICCFamilyFixtureTests {
	/// Fixtures that carry an admitted profile, with the colour space libjxl
	/// derives from it. The `on_` ones pair a profile with the other
	/// component count.
	static let admitted: [(name: String, colorSpace: ICCProfile.ColorSpace)] = [
		("icc_srgb_v2_curv", .rgb), ("icc_rec2020_g24_v4", .rgb),
		("icc_cicp_srgb", .rgb), ("icc_sgrey_v4_gray", .gray),
		("icc_sgrey_v2_curv_gray", .gray), ("icc_sgrey_v4_on_colour", .gray),
		("icc_srgb_v2_on_gray", .rgb), ("icc_cmyk_lut", .rgb),
		("icc_lut_mab_lab", .rgb), ("icc_lut_mab_xyz", .rgb),
		("icc_lut_mft2_lab", .rgb), ("icc_lut_mft1_xyz", .rgb),
		("icc_lut_rgb_4in", .rgb), ("icc_lut_2clr", .unknown),
		("icc_lut_gray_lab", .gray), ("icc_b2a_matrix", .rgb),
	]

	/// Each committed family profile is admitted with the colour space libjxl
	/// derives from it.
	@Test("real family profiles are admitted with their derived colour space")
	func realProfilesAdmittedWithDerivedColorSpace() throws {
		for family in Self.admitted {
			let image = try JPEGParser.parse(JPEGParserTests.fixture(family.name))
			let profile = try ICCProfile(validating: #require(image.iccProfile))
			#expect(profile.colorSpace == family.colorSpace, "\(family.name)")
		}
	}

	/// Each family JPEG recompresses with want_icc, the derived colour space
	/// and the verbatim profile, and the frame after the header is unchanged
	/// by the profile.
	@Test("real family profile JPEGs recompress carrying the profile")
	func realProfileJPEGsRecompress() throws {
		for family in Self.admitted {
			try PortableJPEGRecompressionTests.expectProfiled(
				family.name, colorSpace: Int(family.colorSpace.rawValue))
		}
	}

	/// The image header through the coded ICC equals the bytes pinned cjxl
	/// -e 4 -j 1 writes for the same JPEG.
	@Test("the profiled header matches pinned cjxl")
	func profiledHeaderMatchesPinnedCJXL() throws {
		for family in Self.admitted {
			let golden = try JPEGParserTests.fixture(family.name + ".header", "bin")
			let transcode = try JPEGTranscode(
				JPEGParser.parse(JPEGParserTests.fixture(family.name)))
			let header = try PortableJPEGRecompressionTests.headerBytes(transcode)
			#expect(header.count < golden.count, "\(family.name)")
			#expect(Array(golden.prefix(header.count)) == header, "\(family.name)")
			let stream = try Encoder.encodeJPEG(transcode)
			#expect(
				Array(golden.prefix(header.count))
					== Array(stream.prefix(header.count)))
		}
	}

	/// A B2A0 whose grid has a single point is malformed; pinned cjxl rejects
	/// the profile, so the JPEG takes the pixel path.
	@Test("a LUT profile pinned cjxl rejects falls back to the pixel path")
	func cjxlRejectedLUTProfileFallsBack() throws {
		let jpeg = try JPEGParserTests.fixture("icc_b2a_malformed")
		let profile = try #require(try JPEGParser.parse(jpeg).iccProfile)
		let rejection = ICCProfile.Rejection.malformedLookupTable(
			signature: ICCProfile.signature("B2A0"))
		#expect(throws: rejection) {
			try ICCProfile(validating: profile)
		}
		#expect(Encoder.recompressJPEG(jpeg) == nil)
	}

	#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
		/// A Lab data space codes the Unknown colour space as a two-part enum,
		/// which only a decoder that shares no code with the writer can check.
		@Test(
			"djxl rebuilds a JPEG whose profile has a Lab data space",
			.enabled(if: ExternalDecoder.binary(variable: "DJXL_REFERENCE") != nil))
		func unknownColorSpaceRebuilds() throws {
			typealias Builder = ICCProfileTests.Builder
			let binary = try #require(
				ExternalDecoder.binary(variable: "DJXL_REFERENCE"))
			var lab = Builder()
			lab.setHeader(16, Builder.ascii("Lab "))
			let source = JPEGParserTests.withMarkers(
				PortableJPEGRecompressionTests.iccChunks(lab.bytes),
				in: try JPEGParserTests.fixture("small_444"))
			let container = try #require(Encoder.recompressJPEG(source))
			#expect(
				(try? DJXLReconstructionTests.reconstruct(container, binary: binary))
					== source)
		}
	#endif

	@Test(
		"every profile in the detect goldens detects the transfer function pinned libjxl detects, and PQ or HLG is rejected"
	)
	func detectionMatchesPinnedLibjxl() throws {
		for golden in try ICCDetectGoldens.load().profiles {
			#expect(!golden.gammaFromTableFit, "\(golden.name)")
			let parsed = try ICCParsedProfile(golden.bytes)
			let detected = golden.encoding.transferFunction(of: parsed)
			#expect(detected == golden.detected, "\(golden.name)")

			let isHDR = detected == .pq || detected == .hlg
			do {
				_ = try ICCProfile(validating: golden.bytes)
				#expect(!isHDR, "\(golden.name)")
			} catch {
				#expect(
					isHDR && error == .highDynamicRangeTransfer,
					"\(golden.name)")
			}
		}
	}

	@Test(
		"a JPEG whose profile pinned libjxl detects as PQ or HLG falls back to the pixel path"
	)
	func detectedHDRProfileFallsBack() throws {
		let names = [
			"icc_pq_hlg_rgb_e_srgb_pq", "icc_pq_hlg_rgb_e_srgb_hlg",
			"icc_pq_hlg_rgb_dci_2100_pq", "icc_pq_hlg_gray_pq",
			"icc_pq_hlg_rec2020_pq_scaled",
		]
		for name in names {
			let jpeg = try JPEGParserTests.fixture(name)
			let profile = try #require(try JPEGParser.parse(jpeg).iccProfile)
			#expect(throws: ICCProfile.Rejection.highDynamicRangeTransfer, "\(name)") {
				try ICCProfile(validating: profile)
			}
			#expect(Encoder.recompressJPEG(jpeg) == nil, "\(name)")
		}
	}

	@Test("a PQ-like profile pinned libjxl does not detect is admitted and recompresses")
	func undetectedHDRLikeProfileRecompresses() throws {
		for name in [
			"icc_pq_hlg_rec2020_pq_unscaled", "icc_pq_hlg_rgb_e_srgb_pq_perturbed",
		] {
			try PortableJPEGRecompressionTests.expectProfiled(name)
		}
	}
}
