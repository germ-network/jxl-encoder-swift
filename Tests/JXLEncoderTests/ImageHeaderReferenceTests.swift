import Testing

@testable import JXLEncoder

/// Expected bytes are the whole codestream header of `cjxl -e 4 -d 1
/// --container=0` at libjxl a7a9c787, encoding an 8-bit sRGB PNG of each size
/// (Reference/make_header_goldens.py). PNG input matters: cjxl's PNM reader
/// signals perceptual intent, while its PNG reader (apng.cc:814) and the
/// encoder's default ColorEncoding are relative.
@Suite("ImageHeader against cjxl")
struct ImageHeaderReferenceTests {
	struct Golden: Sendable, CustomTestStringConvertible {
		let width: Int
		let height: Int
		let isGrayscale: Bool
		let ratio: Int
		let isSmall: Bool
		let bytes: [UInt8]
		var testDescription: String { "\(width)x\(height)\(isGrayscale ? " gray" : "")" }
	}

	static let goldens: [Golden] = [
		Golden(
			width: 600, height: 600, isGrayscale: false, ratio: 1, isSmall: false,
			bytes: [0xFF, 0x0A, 0xBA, 0x12, 0x19]),
		Golden(
			width: 200, height: 200, isGrayscale: false, ratio: 1, isSmall: true,
			bytes: [0xFF, 0x0A, 0x71, 0x06]),
		Golden(
			width: 512, height: 512, isGrayscale: false, ratio: 1, isSmall: false,
			bytes: [0xFF, 0x0A, 0xF8, 0x9F, 0x01]),
		Golden(
			width: 256, height: 256, isGrayscale: false, ratio: 1, isSmall: true,
			bytes: [0xFF, 0x0A, 0x7F, 0x06]),
		Golden(
			width: 264, height: 264, isGrayscale: false, ratio: 1, isSmall: false,
			bytes: [0xFF, 0x0A, 0x38, 0x98, 0x01]),
		Golden(
			width: 1200, height: 1000, isGrayscale: false, ratio: 2, isSmall: false,
			bytes: [0xFF, 0x0A, 0x3A, 0x1F, 0x1A]),
		Golden(
			width: 1201, height: 1000, isGrayscale: false, ratio: 0, isSmall: false,
			bytes: [0xFF, 0x0A, 0x3A, 0x1F, 0x08, 0x96, 0x0C]),
		Golden(
			width: 300, height: 200, isGrayscale: false, ratio: 4, isSmall: true,
			bytes: [0xFF, 0x0A, 0x31, 0x07]),
		Golden(
			width: 1777, height: 1000, isGrayscale: false, ratio: 5, isSmall: false,
			bytes: [0xFF, 0x0A, 0x3A, 0x1F, 0x1D]),
		Golden(
			width: 1778, height: 1000, isGrayscale: false, ratio: 0, isSmall: false,
			bytes: [0xFF, 0x0A, 0x3A, 0x1F, 0x28, 0xDE, 0x0C]),
		Golden(
			width: 320, height: 256, isGrayscale: false, ratio: 6, isSmall: true,
			bytes: [0xFF, 0x0A, 0xBF, 0x07]),
		Golden(
			width: 9, height: 7, isGrayscale: false, ratio: 3, isSmall: false,
			bytes: [0xFF, 0x0A, 0x30, 0xB0, 0x01]),
		Golden(
			width: 2000, height: 1000, isGrayscale: false, ratio: 7, isSmall: false,
			bytes: [0xFF, 0x0A, 0x3A, 0x1F, 0x1F]),
		Golden(
			width: 250, height: 200, isGrayscale: false, ratio: 6, isSmall: true,
			bytes: [0xFF, 0x0A, 0xB1, 0x07]),
		Golden(
			width: 248, height: 8, isGrayscale: false, ratio: 0, isSmall: true,
			bytes: [0xFF, 0x0A, 0x01, 0xFC]),
		Golden(
			width: 8, height: 256, isGrayscale: false, ratio: 0, isSmall: true,
			bytes: [0xFF, 0x0A, 0x3F, 0xC0]),
		// Threshold witnesses: the first of two matching ratios (4/3 and 5/4 both
		// floor to 10), and each clause of the small rule deciding alone.
		Golden(
			width: 10, height: 8, isGrayscale: false, ratio: 3, isSmall: true,
			bytes: [0xFF, 0x0A, 0xC1, 0x06]),
		Golden(
			width: 264, height: 8, isGrayscale: false, ratio: 0, isSmall: false,
			bytes: [0xFF, 0x0A, 0x38, 0x00, 0x0E, 0x0E]),
		Golden(
			width: 252, height: 8, isGrayscale: false, ratio: 0, isSmall: false,
			bytes: [0xFF, 0x0A, 0x38, 0x00, 0xF6, 0x0D]),
		Golden(
			width: 8, height: 264, isGrayscale: false, ratio: 0, isSmall: false,
			bytes: [0xFF, 0x0A, 0x38, 0x08, 0x0E, 0x0C]),
		// Gray with XYB is a state production never writes (gray is JPEG-only);
		// it witnesses that a gray colour encoding stays explicit.
		Golden(
			width: 64, height: 64, isGrayscale: true, ratio: 1, isSmall: true,
			bytes: [0xFF, 0x0A, 0x4F, 0x40, 0x52, 0xDC, 0x08]),
	]

	/// `SizeHeader::Set` picks the first exact `floor(height * ratio)` match and
	/// the div8 form only for heights ≤ 256 that are multiples of 8.
	@Test(arguments: goldens)
	func sizeHeaderSelectsUpstreamForm(golden: Golden) throws {
		let size = try ImageHeader.SizeHeader(width: golden.width, height: golden.height)
		#expect(size.ratio == golden.ratio)
		#expect(size.isSmall == golden.isSmall)
	}

	/// The floor is a 64-bit product: 16/9 and 12/10 of these heights overflow 32 bits.
	@Test
	func sizeHeaderRatioFloorDoesNotWrapAt32Bits() throws {
		#expect(try ImageHeader.SizeHeader(width: 1 << 30, height: 9 << 26).ratio == 5)
		#expect(
			try ImageHeader.SizeHeader(width: 600_000_000, height: 500_000_000).ratio
				== 2)
	}

	/// Every form reads back to its dimensions through `SizeHeader::VisitFields`'
	/// field order, up to the 2^30 side the U32 distribution codes.
	@Test
	func sizeHeaderRoundTripsThroughUpstreamFieldOrder() throws {
		let big = 1 << 30
		var sizes = Self.goldens.map { ($0.width, $0.height) }
		sizes += [
			(1, 1), (8, 8), (256, 256), (257, 257), (512, 513), (8192, 8193),
			(8193, 8192), (262_144, 1), (1, 262_145), (big, 1), (1, big), (big, big),
			(big, big / 2), (2 * 256, 256),
		]
		for (width, height) in sizes {
			let size = try ImageHeader.SizeHeader(width: width, height: height)
			var writer = BitWriter()
			size.write(to: &writer)
			let written = writer.bitsWritten
			writer.zeroPadToByte()
			var bits = ImageHeaderTests.HeaderBits(bytes: writer.take())
			let decoded = bits.sizeHeader()
			#expect(
				decoded.width == width && decoded.height == height,
				"\(width)x\(height)")
			#expect(decoded.ratio == size.ratio && decoded.isSmall == size.isSmall)
			#expect(decoded.bitCount == written)
		}
	}

	/// Sides up to 2^30 and areas up to 2^40 are accepted, one past either is
	/// rejected, as `VerifyLevelSettings` returns -1 (encode.cc:569-572).
	@Test
	func dimensionLimitsFollowUpstreamLevelCheck() throws {
		func write(_ width: Int, _ height: Int) throws {
			var writer = BitWriter()
			try ImageHeader.write(
				width: width, height: height, transferFunction: .sRGB, to: &writer)
		}
		let side = 1 << 30
		try write(side, 1)
		try write(1, side)
		try write(1 << 20, 1 << 20)
		try write(side, 1 << 10)
		try write(1 << 10, side)
		for (width, height) in [(side + 1, 1), (1, side + 1), (side + 1, side + 1)] {
			#expect(throws: EncoderError.imageTooLarge(width: width, height: height)) {
				try write(width, height)
			}
		}
		// 2^40 + 2^20 > 2^40 with both sides within 2^30.
		#expect(throws: EncoderError.imageTooLarge(width: 1 << 20, height: (1 << 20) + 1)) {
			try write(1 << 20, (1 << 20) + 1)
		}
		#expect(throws: EncoderError.imageTooLarge(width: (1 << 20) + 1, height: 1 << 20)) {
			try write((1 << 20) + 1, 1 << 20)
		}
		#expect(throws: EncoderError.imageTooLarge(width: side, height: (1 << 10) + 1)) {
			try write(side, (1 << 10) + 1)
		}
		#expect(throws: EncoderError.emptyImage) { try write(0, 1) }
		#expect(throws: EncoderError.emptyImage) { try write(1, 0) }
	}

	/// The colour encoding is all_default exactly for RGB, no profile, sRGB:
	/// gray, linear and profiled headers keep their explicit fields.
	@Test
	func colorEncodingAllDefaultMatchesUpstream() throws {
		for xyb in [true, false] {
			for gray in [true, false] {
				for tf in [TransferFunction.sRGB, .linear] {
					for profiled in [false, true] where !(profiled && gray) {
						var writer = BitWriter()
						try ImageHeader.write(
							width: 64, height: 64, transferFunction: tf,
							xybEncoded: xyb,
							isGrayscale: gray,
							iccProfile: profiled
								? try ImageHeaderTests.displayP3()
								: nil,
							to: &writer)
						var bits = ImageHeaderTests.HeaderBits(
							bytes: writer.take())
						_ = bits.read(16)
						_ = bits.sizeHeader()
						let isDefault = !gray && !profiled && tf == .sRGB
						if xyb && isDefault {
							// The whole ImageMetadata is all_default, colour encoding included.
							#expect(bits.read(1) == 1)
							continue
						}
						#expect(
							bits.read(1) == 0,
							"metadata is not all_default")
						_ = bits.read(8)  // through xyb_encoded
						#expect(
							(bits.read(1) == 1) == isDefault,
							"xyb \(xyb) gray \(gray) \(tf) profiled \(profiled)"
						)
					}
				}
			}
		}
	}

	/// 8-bit input declares 8-bit integer samples and float input declares
	/// float32 with 8 exponent bits. modular_16_bit_buffer_sufficient is set for
	/// XYB, and otherwise only at 12 bits or fewer (encode.cc:1328-1331).
	@Test
	func sampleFormatFieldsFollowInput() throws {
		for (xyb, format, modular16) in [
			(true, SampleFormat.uint8, true), (true, .float32, true),
			(false, .uint8, true), (false, .float32, false),
		] {
			var writer = BitWriter()
			try ImageHeader.write(
				width: 64, height: 64, transferFunction: .linear, xybEncoded: xyb,
				isGrayscale: false, sampleFormat: format, to: &writer)
			var bits = ImageHeaderTests.HeaderBits(bytes: writer.take())
			_ = bits.read(16)
			_ = bits.sizeHeader()
			let label = "xyb \(xyb) \(format)"
			#expect(bits.read(1) == 0, "\(label) all_default")
			#expect(bits.read(1) == 0, "\(label) extra_fields")
			#expect(bits.read(1) == (format == .float32 ? 1 : 0), "\(label) floating")
			#expect(bits.read(2) == 0, "\(label) bits_per_sample selector")
			if format == .float32 {
				#expect(bits.read(4) == 7, "\(label) exponent bits")
			}
			#expect(bits.read(1) == (modular16 ? 1 : 0), "\(label) modular16")
		}
		var defaults = BitWriter()
		try ImageHeader.write(
			width: 64, height: 64, transferFunction: .sRGB, xybEncoded: true,
			isGrayscale: false, sampleFormat: .uint8, to: &defaults)
		var bits = ImageHeaderTests.HeaderBits(bytes: defaults.take())
		_ = bits.read(16)
		_ = bits.sizeHeader()
		#expect(bits.read(1) == 1, "8-bit XYB sRGB metadata is all_default")
		var float = BitWriter()
		try ImageHeader.write(
			width: 64, height: 64, transferFunction: .sRGB, xybEncoded: true,
			isGrayscale: false, sampleFormat: .float32, to: &float)
		var floatBits = ImageHeaderTests.HeaderBits(bytes: float.take())
		_ = floatBits.read(16)
		_ = floatBits.sizeHeader()
		#expect(floatBits.read(1) == 0, "float32 metadata is not all_default")
	}

	/// The pixel path's whole header equals cjxl's.
	@Test(arguments: goldens)
	func pixelHeaderMatchesCjxl(golden: Golden) throws {
		var writer = BitWriter()
		try ImageHeader.write(
			width: golden.width, height: golden.height, transferFunction: .sRGB,
			xybEncoded: true, isGrayscale: golden.isGrayscale, to: &writer)
		#expect(writer.take() == golden.bytes)
	}

	/// The JPEG transcode header equals the committed cjxl -j output's prefix
	/// (Fixtures/ac_entropy_jpeg_2x1.jxl, 513x267, colour encoding all_default).
	@Test
	func jpegHeaderMatchesCjxl() throws {
		var writer = BitWriter()
		try ImageHeader.write(
			width: 513, height: 267, transferFunction: .sRGB, xybEncoded: false,
			to: &writer)
		let header = writer.take()
		let fixture = try JPEGParserTests.fixture("ac_entropy_jpeg_2x1", "jxl")
		#expect(Array(fixture.prefix(header.count)) == header)
	}
}

#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation

	@Suite("ImageHeader independent decoding")
	struct ImageHeaderNativeIntegrationTests {
		/// djxl decodes Swift's output for every size-header form with the
		/// encoded dimensions and an 8-bit declared sample depth. The binary comes
		/// only from `DJXL_REFERENCE`, as in `DJXLReconstructionTests`.
		@Test(
			.enabled(if: ExternalDecoder.binary(variable: "DJXL_REFERENCE") != nil),
			arguments: ImageHeaderReferenceTests.goldens.filter { !$0.isGrayscale })
		func djxlDecodesEverySizeFormAsEightBit(golden: ImageHeaderReferenceTests.Golden)
			throws
		{
			let binary = try #require(
				ExternalDecoder.binary(variable: "DJXL_REFERENCE"))
			let image = try ConcurrentEncodeTests.image(
				width: golden.width, height: golden.height)
			let stream = try Encoder.encode(image, distance: 1.0)
			let directory = FileManager.default.temporaryDirectory
				.appendingPathComponent("djxl-\(UUID().uuidString)")
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			defer { try? FileManager.default.removeItem(at: directory) }
			let input = directory.appendingPathComponent("in.jxl")
			let output = directory.appendingPathComponent("out.ppm")
			try Data(stream).write(to: input)
			let process = Process()
			process.executableURL = URL(fileURLWithPath: binary)
			process.arguments = [input.path, output.path]
			process.standardOutput = FileHandle.nullDevice
			process.standardError = FileHandle.nullDevice
			try process.run()
			process.waitUntilExit()
			#expect(process.terminationStatus == 0)
			let decoded = [UInt8](try Data(contentsOf: output))
			let header = "P6\n\(golden.width) \(golden.height)\n255\n"
			#expect(decoded.starts(with: Array(header.utf8)))
			#expect(
				decoded.count == header.utf8.count + golden.width * golden.height
					* 3)
		}
	}
#endif
