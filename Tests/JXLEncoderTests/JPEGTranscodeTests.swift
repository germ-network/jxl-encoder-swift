import Testing

@testable import JXLEncoder

/// The transcode view has to reproduce libjxl's ingestion exactly, because the
/// coefficients cross into the JXL bitstream untouched: any disagreement about
/// which component a channel reads, or which way a block is transposed, decodes
/// as swapped colours or a transposed image rather than as a coding error.
@Suite("JPEG transcode layout")
struct JPEGTranscodeTests {
	@Test(
		"RGB channels retain component order and use the mapped quantizers for coded DC")
	func rgbChannelOrderAndShiftedDC() throws {
		let base = try JPEGParserTests.fixture("rgb_coded_dc")
		let image = try JPEGParser.parse(base)
		let transcode = try JPEGTranscode(image)
		#expect(transcode.componentMap == [0, 1, 2])
		#expect((0..<3).map { transcode.component($0).identifier } == [0x52, 0x47, 0x42])
		let rawDCs = image.components.map { $0.coefficients[0] }
		#expect(Set(rawDCs).count == 3)
		#expect(
			(0..<3).map { image.quantTables[image.components[$0].quantTableIndex][0] }
				== [3, 5, 7])
		for channel in 0..<3 {
			let source = image.components[channel]
			let q00 = image.quantTables[source.quantTableIndex][0]
			let raw = source.coefficients[0]
			#expect(transcode.block(channel: channel, x: 0, y: 0)[0] == raw)
			#expect(transcode.dc(channel: channel, x: 0, y: 0) == raw)
			#expect(transcode.codedDC(raw, channel: channel) == raw + Int32(1024 / q00))
		}
	}

	@Test("channel quantization views consume immutable component-bound values")
	func quantizationViewsUseBoundTables() throws {
		var data = try JPEGParserTests.fixture("scan_420_111")
		let frame = try #require(JPEGParserTests.segmentOffset(data, marker: 0xC0)) + 2
		for component in 0..<3 { data[frame + 6 + component * 3 + 2] = 0 }
		let scans = JPEGParserTests.markerOffsets(0xDA, in: data)
		data.insert(
			contentsOf: JPEGParserTests.quantTableSegment(destination: 0, value: 7),
			at: scans[1])
		let nextScans = JPEGParserTests.markerOffsets(0xDA, in: data)
		data.insert(
			contentsOf: JPEGParserTests.quantTableSegment(destination: 0, value: 9),
			at: nextScans[2])
		let transcode = try JPEGTranscode(JPEGParser.parse(data))
		#expect(transcode.component(0).quantTableIndex == 5)
		#expect(transcode.component(1).quantTableIndex == 4)
		#expect(transcode.component(2).quantTableIndex == 0)
		#expect(transcode.quantTable(channel: 0) == [UInt16](repeating: 9, count: 64))
		#expect(transcode.quantTable(channel: 1) == [UInt16](repeating: 7, count: 64))
		#expect(transcode.dcQuantization(channel: 0) == Float(255 * 8) / 9)
	}

	@Test(
		"grayscale sampling uses source modes and existing fallback")
	func grayscaleSamplingUsesExistingModes() throws {
		let gray = try JPEGParserTests.fixture("hopper_gray_odd")
		let factorOffset =
			try #require(JPEGParserTests.segmentOffset(gray, marker: 0xC0)) + 2 + 7
		// libjxl copies the factors to all three channels and maps them with
		// `YCbCrChromaSubsampling::Set` (enc_jpeg_data.cc:229-236,
		// frame_header.h:103-120): 2x2 codes modes [1, 1, 1], which has no
		// relative shift but is not the [0, 0, 0] of 1x1.
		for (factor, mode): (UInt8, Int) in [(0x11, 0), (0x22, 1)] {
			var modified = gray
			modified[factorOffset] = factor
			let transcode = try JPEGTranscode(JPEGParser.parse(modified))
			#expect(transcode.componentMap == [0, 0, 0])
			#expect(transcode.subsampling.is444)
			#expect(transcode.subsampling.channelMode == [mode, mode, mode])
		}
		var unsupported = gray
		for factor: UInt8 in [0x33, 0x44] {
			unsupported[factorOffset] = factor
			#expect(throws: JPEGTranscode.TranscodeError.unsupportedSubsampling) {
				try JPEGTranscode(JPEGParser.parse(unsupported))
			}
		}
	}

	@Test(
		"an admitted profile is carried and one outside the family cannot enter coefficient coding"
	)
	func unsupportedColorInterpretation() throws {
		let profile = try JPEGParserTests.fixture("display_p3_profile")
		var image = try JPEGParser.parse(profile)
		#expect(try JPEGTranscode(image).iccProfile?.bytes == image.iccProfile)
		image.iccProfile?[8] = 5
		#expect(throws: JPEGTranscode.TranscodeError.unsupportedColorInterpretation) {
			try JPEGTranscode(image)
		}
	}

	/// Admission depends on the profile alone, whatever the source's component count.
	@Test("a grayscale source admits a profile")
	func grayscaleSourceAdmitsProfile() throws {
		let profile = try ImageHeaderTests.displayP3().bytes
		let source = JPEGParserTests.withMarkers(
			PortableJPEGRecompressionTests.iccChunks(profile),
			in: try JPEGParserTests.fixture("hopper_gray_odd"))
		let transcode = try JPEGTranscode(JPEGParser.parse(source))
		#expect(transcode.isGrayscale)
		#expect(transcode.iccProfile?.bytes == profile)
	}

	static func transcode(_ name: String) throws -> JPEGTranscode {
		try JPEGTranscode(try JPEGParser.parse(try JPEGParserTests.fixture(name)))
	}

	/// libjxl's `JpegOrder(kYCbCr, is_gray: false)` is `{1, 0, 2}`: JXL orders
	/// channels X, Y, B, and a YCbCr transform reads those as Cb, Y, Cr.
	@Test("colour channels map Cb, Y, Cr")
	func colourChannelOrder() throws {
		let transcode = try Self.transcode("small_444")
		#expect(transcode.componentMap == [1, 0, 2])
		// Component identifiers in a JFIF file are 1=Y, 2=Cb, 3=Cr.
		#expect(transcode.component(0).identifier == 2)
		#expect(transcode.component(1).identifier == 1)
		#expect(transcode.component(2).identifier == 3)
	}

	/// `JpegOrder(_, is_gray: true)` is `{0, 0, 0}` — one component, read three
	/// times, and the chroma planes come out zero.
	@Test("grey maps every channel to the single component")
	func greyChannelOrder() throws {
		let transcode = try Self.transcode("hopper_gray_odd")
		#expect(transcode.componentMap == [0, 0, 0])
		#expect(transcode.subsampling.is444)
		let sampledGray = try Self.transcode("hopper_gray_2x2_odd")
		#expect(sampledGray.subsampling.is444)
		#expect(sampledGray.component(1).blocksPerLine == 14)
		#expect(sampledGray.component(1).blocksPerColumn == 10)
	}

	/// JXL transposes the DCT relative to JPEG, so both the coefficients and the
	/// quantization table are indexed the other way round.
	@Test("blocks are transposed")
	func blockTransposed() throws {
		let transcode = try Self.transcode("small_444")
		let component = transcode.component(1)
		let block = transcode.block(channel: 1, x: 0, y: 0)
		for row in 0..<8 {
			for column in 0..<8 {
				#expect(
					block[column * 8 + row]
						== component.coefficients[row * 8 + column])
			}
		}
		// A transpose is only observable on an asymmetric block, so make sure the
		// fixture actually has off-diagonal structure to catch it.
		var asymmetric = false
		for row in 0..<8 {
			for column in 0..<8 where row != column {
				let a = component.coefficients[row * 8 + column]
				let b = component.coefficients[column * 8 + row]
				if a != b { asymmetric = true }
			}
		}
		#expect(asymmetric, "fixture block is symmetric — the test cannot fail")
	}

	@Test("quant tables are transposed")
	func quantTransposed() throws {
		let transcode = try Self.transcode("small_444")
		let raw = transcode.image.quantTables[transcode.component(1).quantTableIndex]
		let transposed = transcode.quantTable(channel: 1)
		for y in 0..<8 {
			for x in 0..<8 {
				#expect(transposed[8 * x + y] == raw[8 * y + x])
			}
		}
	}

	/// `dcquantization[c] = 255 * 8 / quant[0]`, and the DC coefficient itself
	/// crosses over untouched because a JPEG transcode signals YCbCr.
	@Test("DC quantization and values")
	func dcHandling() throws {
		let transcode = try Self.transcode("small_444")
		for channel in 0..<3 {
			let quant = transcode.image.quantTables[
				transcode.component(channel).quantTableIndex][0]
			#expect(
				transcode.dcQuantization(channel: channel) == 255 * 8 / Float(quant)
			)
		}
		let dc = transcode.dc(channel: 1, x: 0, y: 0)
		#expect(dc == transcode.component(1).coefficients[0])
		#expect(dc == transcode.block(channel: 1, x: 0, y: 0)[0])
	}

	/// Subsampling comes from the JPEG's sampling factors and has to survive the
	/// same component swap the channels do.
	@Test(
		"subsampling follows the sampling factors",
		arguments: [
			("small_444", true), ("small_422", false), ("small_440", false),
			("hopper_420_odd", false),
		])
	func subsampling(name: String, is444: Bool) throws {
		let transcode = try Self.transcode(name)
		#expect(transcode.subsampling.is444 == is444)
		// Luma is never subsampled, and it sits in channel 1.
		#expect(transcode.subsampling.horizontalShift(1) == 0)
		#expect(transcode.subsampling.verticalShift(1) == 0)
	}

	/// 4:1:1 needs a horizontal shift of two, and JXL carries a two-bit mode per
	/// channel covering shifts of zero and one only. This is a limit of the
	/// format rather than of the port — `cjxl --lossless_jpeg=1` refuses the same
	/// file — so such input has to fall back to the pixel path.
	@Test("4:1:1 is refused because JXL cannot express it")
	func subsamplingBeyondTheFormat() throws {
		let image = try JPEGParser.parse(try JPEGParserTests.fixture("small_411"))
		#expect(image.components[1].horizontalSampling == 1)
		#expect(image.components[0].horizontalSampling == 4)
		#expect(throws: JPEGTranscode.TranscodeError.unsupportedSubsampling) {
			try JPEGTranscode(image)
		}
	}

	/// libjxl reads the uniform factors (enc_jpeg_data.cc:221-227) but refuses
	/// any subsampled frame without the YCbCr transform (enc_frame.cc:399-405),
	/// and cjxl --lossless_jpeg=1 fails on this file, so RGB stays 1x1 only.
	@Test("RGB with uniform 2x1 sampling is refused, as cjxl refuses it")
	func rgbUniformSamplingRefused() throws {
		let source = try JPEGParserTests.fixture("rgb_uniform_2x1")
		let image = try JPEGParser.parse(source)
		#expect(image.sourceIsRGB)
		#expect(image.components.allSatisfy { $0.horizontalSampling == 2 })
		#expect(image.components.allSatisfy { $0.verticalSampling == 1 })
		#expect(throws: JPEGTranscode.TranscodeError.unsupportedSubsampling) {
			try JPEGTranscode(image)
		}
		#expect(Encoder.recompressJPEG(source) == nil)
	}

	/// Every block the JPEG stores must be addressable, including the padding
	/// blocks past the image edge that the MCU grid forces.
	@Test("every stored block is addressable", arguments: ["small_444", "small_422"])
	func blocksAddressable(name: String) throws {
		let transcode = try Self.transcode(name)
		for channel in 0..<3 {
			let component = transcode.component(channel)
			let last = transcode.block(
				channel: channel,
				x: component.blocksPerLine - 1, y: component.blocksPerColumn - 1)
			#expect(last.count == 64)
			#expect(
				component.coefficients.count
					== component.blocksPerLine * component.blocksPerColumn * 64)
		}
	}
}
