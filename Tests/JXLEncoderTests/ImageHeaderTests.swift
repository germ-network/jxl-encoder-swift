import Testing

@testable import JXLEncoder

/// Header-writer tests that read the written bits back field by field, following
/// libjxl's field coders; byte-exact comparison against full-libjxl output is in
/// `ImageHeaderReferenceTests`.
@Suite("ImageHeader")
struct ImageHeaderTests {
	struct HeaderBits {
		let bytes: [UInt8]
		var offset = 0

		mutating func read(_ count: Int) -> Int {
			var value = 0
			for bit in 0..<count {
				value |= Int((bytes[offset / 8] >> (offset % 8)) & 1) << bit
				offset += 1
			}
			return value
		}

		/// An `Enum` field (fields.h:206-215): 0 and 1 directly, 2...17 as
		/// selector 2 and four bits.
		mutating func enumValue() -> Int {
			switch read(2) {
			case 2: read(4) + 2
			case 3: read(6) + 18
			case let value: value
			}
		}

		/// Reads a `SizeHeader` in `VisitFields` order (headers.cc:129-153).
		mutating func sizeHeader() -> (
			width: Int, height: Int, ratio: Int, isSmall: Bool, bitCount: Int
		) {
			let start = offset
			let isSmall = read(1) == 1
			func large() -> Int {
				let bits = [9, 13, 18, 30][read(2)]
				return read(bits) + 1
			}
			let height = isSmall ? (read(5) + 1) * 8 : large()
			let ratio = read(3)
			let width: Int
			if ratio == 0 {
				width = isSmall ? (read(5) + 1) * 8 : large()
			} else {
				let ratios = [
					(1, 1), (12, 10), (4, 3), (3, 2), (16, 9), (5, 4), (2, 1),
				]
				width = height * ratios[ratio - 1].0 / ratios[ratio - 1].1
			}
			return (width, height, ratio, isSmall, offset - start)
		}

		/// Reads a `U64` field as libjxl `U64Coder::Read` does (fields.cc:494-520).
		mutating func u64() -> UInt64 {
			switch read(2) {
			case 0: return 0
			case 1: return 1 + UInt64(read(4))
			case 2: return 17 + UInt64(read(8))
			default:
				var result = UInt64(read(12))
				var shift: UInt64 = 12
				while read(1) == 1 {
					if shift == 60 {
						result |= UInt64(read(4)) << shift
						break
					}
					result |= UInt64(read(8)) << shift
					shift += 8
				}
				return result
			}
		}
	}

	func header(
		width: Int,
		height: Int,
		transferFunction: TransferFunction = .linear
	) throws -> [UInt8] {
		var w = BitWriter()
		try ImageHeader.write(
			width: width, height: height, transferFunction: transferFunction,
			xybEncoded: true, isGrayscale: false, to: &w)
		return w.take()
	}

	/// Orientation 2...8 makes the metadata non-default with extra fields: the
	/// orientation minus one in three bits, three false flags (intrinsic size,
	/// preview, animation), and an all-default tone mapping after the colour
	/// encoding (image_metadata.cc:296-313, :344-346).
	@Test("orientation is coded as libjxl's extra fields", arguments: 1...8)
	func orientationExtraFields(orientation: Int) throws {
		func writeHeader(
			xybEncoded: Bool, transferFunction: TransferFunction = .sRGB
		) throws -> [UInt8] {
			var w = BitWriter()
			try ImageHeader.write(
				width: 64, height: 64, transferFunction: transferFunction,
				xybEncoded: xybEncoded, isGrayscale: false,
				orientation: orientation, to: &w)
			return w.take()
		}

		func checkPadding(_ bytes: [UInt8], _ bits: inout HeaderBits) {
			#expect(bytes.count == (bits.offset + 7) / 8)
			let rem = bits.offset % 8
			if rem != 0 {
				#expect(bits.read(8 - rem) == 0)
			}
		}

		// All-default XYB shape: orientation 1 uses metadata all_default = 1;
		// orientations 2...8 force non-default metadata with extra_fields = 1.
		do {
			let bytes = try writeHeader(xybEncoded: true)
			var bits = HeaderBits(bytes: bytes)
			#expect(bits.read(16) == 0x0AFF)
			_ = bits.sizeHeader()
			let allDefault = bits.read(1)
			if orientation == 1 {
				#expect(allDefault == 1)
			} else {
				#expect(allDefault == 0)
				#expect(bits.read(1) == 1)  // extra_fields
				#expect(bits.read(3) == orientation - 1)
				#expect(bits.read(1) == 0)  // have_intrinsic_size
				#expect(bits.read(1) == 0)  // have_preview
				#expect(bits.read(1) == 0)  // have_animation
				#expect(bits.read(1) == 0)  // uint
				#expect(bits.read(2) == 0)  // 8-bit
				#expect(bits.read(1) == 1)  // modular_16_bit_buffer_sufficient
				#expect(bits.read(2) == 0)  // num_extra_channels
				#expect(bits.read(1) == 1)  // xyb_encoded
				#expect(bits.read(1) == 1)  // color_encoding all_default
				#expect(bits.read(1) == 1)  // tone_mapping all_default
				#expect(bits.u64() == 0)  // extensions
			}
			#expect(bits.read(1) == 1)  // transform_data all_default
			checkPadding(bytes, &bits)
		}

		// JPEG YCbCr shape (xybEncoded: false): never metadata all_default.
		do {
			let bytes = try writeHeader(xybEncoded: false)
			var bits = HeaderBits(bytes: bytes)
			#expect(bits.read(16) == 0x0AFF)
			_ = bits.sizeHeader()
			#expect(bits.read(1) == 0)  // metadata all_default = 0
			let extraFields = bits.read(1)
			#expect(extraFields == (orientation == 1 ? 0 : 1))
			if orientation != 1 {
				#expect(bits.read(3) == orientation - 1)
				#expect(bits.read(1) == 0)  // have_intrinsic_size
				#expect(bits.read(1) == 0)  // have_preview
				#expect(bits.read(1) == 0)  // have_animation
			}
			#expect(bits.read(1) == 0)  // uint
			#expect(bits.read(2) == 0)  // 8-bit
			#expect(bits.read(1) == 1)  // modular_16_bit_buffer_sufficient
			#expect(bits.read(2) == 0)  // num_extra_channels
			#expect(bits.read(1) == 0)  // xyb_encoded = false
			#expect(bits.read(1) == 1)  // color_encoding all_default
			if orientation != 1 {
				#expect(bits.read(1) == 1)  // tone_mapping all_default
			}
			#expect(bits.u64() == 0)  // extensions
			#expect(bits.read(1) == 1)  // transform_data all_default
			checkPadding(bytes, &bits)
		}

		// Non-default colour encoding pins tone_mapping after color_encoding.
		do {
			let bytes = try writeHeader(xybEncoded: true, transferFunction: .linear)
			var bits = HeaderBits(bytes: bytes)
			#expect(bits.read(16) == 0x0AFF)
			_ = bits.sizeHeader()
			#expect(bits.read(1) == 0)  // metadata all_default = 0
			#expect(bits.read(1) == (orientation == 1 ? 0 : 1))  // extra_fields
			if orientation != 1 {
				#expect(bits.read(3) == orientation - 1)
				#expect(bits.read(1) == 0)  // have_intrinsic_size
				#expect(bits.read(1) == 0)  // have_preview
				#expect(bits.read(1) == 0)  // have_animation
			}
			#expect(bits.read(1) == 0)  // uint
			#expect(bits.read(2) == 0)  // 8-bit
			#expect(bits.read(1) == 1)  // modular_16_bit_buffer_sufficient
			#expect(bits.read(2) == 0)  // num_extra_channels
			#expect(bits.read(1) == 1)  // xyb_encoded
			#expect(bits.read(1) == 0)  // color_encoding all_default = 0
			#expect(bits.read(1) == 0)  // want_icc
			#expect(bits.enumValue() == 0)  // RGB
			#expect(bits.read(2) == 1)  // D65
			#expect(bits.read(2) == 1)  // sRGB primaries
			#expect(bits.read(1) == 0)  // have_gamma
			#expect(bits.read(2) == 2)  // transfer selector
			#expect(bits.read(4) == Int(TransferFunction.linear.enumValue) - 2)
			#expect(bits.read(2) == 1)  // relative rendering intent
			if orientation != 1 {
				#expect(bits.read(1) == 1)  // tone_mapping all_default
			}
			#expect(bits.u64() == 0)  // extensions
			#expect(bits.read(1) == 1)  // transform_data all_default
			checkPadding(bytes, &bits)
		}
	}

	/// Orientation 1 writes the same bytes as before orientation existed (pinned
	/// by `ImageHeaderReferenceTests` and `ICCFamilyFixtureTests`), and omits
	/// `extra_fields` and `tone_mapping` on every header shape.
	@Test("orientation 1 leaves the header unchanged")
	func uprightHeaderUnchanged() throws {
		let profile = try Self.displayP3()
		let shapes: [(TransferFunction, Bool, Bool, ICCProfile?)] = [
			(.sRGB, true, false, nil),
			(.linear, true, false, nil),
			(.sRGB, true, true, nil),
			(.sRGB, false, false, nil),
			(.sRGB, false, false, profile),
		]
		for (tf, xyb, gray, icc) in shapes {
			var defaultWriter = BitWriter()
			try ImageHeader.write(
				width: 64, height: 64, transferFunction: tf,
				xybEncoded: xyb, isGrayscale: gray, iccProfile: icc,
				to: &defaultWriter)
			var oneWriter = BitWriter()
			try ImageHeader.write(
				width: 64, height: 64, transferFunction: tf,
				xybEncoded: xyb, isGrayscale: gray, iccProfile: icc,
				orientation: 1, to: &oneWriter)
			let bytes = oneWriter.take()
			#expect(bytes == defaultWriter.take())

			var bits = HeaderBits(bytes: bytes)
			#expect(bits.read(16) == 0x0AFF)
			_ = bits.sizeHeader()
			let isAllDefaultShape = xyb && tf == .sRGB && !gray && icc == nil
			if isAllDefaultShape {
				#expect(bits.read(1) == 1)  // all_default metadata
				#expect(bits.read(1) == 1)  // all_default transform_data
			} else {
				#expect(bits.read(1) == 0)  // not all_default metadata
				// extra_fields = 0 (no tone_mapping follows)
				#expect(bits.read(1) == 0)
			}
		}
	}

	@Test("the transfer function is the only field that differs between sRGB and linear")
	func transferFunctionIsOneField() throws {
		func gray(_ tf: TransferFunction) throws -> [UInt8] {
			var w = BitWriter()
			try ImageHeader.write(
				width: 601, height: 599, transferFunction: tf, xybEncoded: false,
				isGrayscale: true, to: &w)
			return w.take()
		}
		let linear = try gray(.linear)
		let srgb = try gray(.sRGB)
		#expect(linear.count == srgb.count)
		#expect(zip(linear, srgb).filter { $0 != $1 }.count == 1)
	}

	@Test("rejects empty and oversized images")
	func bounds() {
		#expect(throws: EncoderError.emptyImage) { try header(width: 0, height: 10) }
		#expect(throws: EncoderError.emptyImage) { try header(width: 10, height: 0) }
		#expect(throws: EncoderError.self) {
			try header(width: ImageHeader.maxDimension + 1, height: 10)
		}
	}

	@Test(
		"the U32 size selector matches each dimension",
		arguments: [
			1, 7, 9, 15, 17, 255, 257, 512, 513, 8192, 8193, 262_144, 262_145,
			ImageHeader.maxDimension,
		])
	func sizeSelectors(dimension: Int) throws {
		let bytes = try header(width: dimension, height: 1000, transferFunction: .sRGB)
		var bits = HeaderBits(bytes: bytes)
		#expect(bits.read(16) == 0x0AFF)
		let size = bits.sizeHeader()
		#expect(size.width == dimension)
		#expect(size.height == 1000)
		#expect(!size.isSmall)
		#expect(size.ratio == 0)
		let widthBits =
			dimension <= 512
			? 9 : dimension <= 8192 ? 13 : dimension <= 262_144 ? 18 : 30
		#expect(size.bitCount == 1 + (2 + 13) + 3 + (2 + widthBits))
		// 8-bit XYB sRGB: all_default metadata and all_default transform data.
		let contentBits = bits.offset + 2
		#expect(bytes.count == (contentBits + 7) / 8)
		if contentBits % 8 != 0 {
			let paddingMask = UInt8(truncatingIfNeeded: 0xFF << (contentBits % 8))
			#expect(bytes.last! & paddingMask == 0)
		}
	}

}

extension ImageHeaderTests {
	static func displayP3() throws -> ICCProfile {
		try ICCProfile(validating: ICCCodecTests.displayP3())
	}

	/// A 64×64 JPEG-transcode header, read through the colour encoding's
	/// all_default bit, which is set exactly when there is no profile.
	static func jpegHeaderBits(
		iccProfile: ICCProfile?, isGrayscale: Bool = false
	) throws -> HeaderBits {
		var w = BitWriter()
		try ImageHeader.write(
			width: 64, height: 64, transferFunction: .sRGB, xybEncoded: false,
			isGrayscale: isGrayscale, iccProfile: iccProfile, to: &w)
		var bits = HeaderBits(bytes: w.take())
		#expect(bits.read(16) == 0x0AFF)
		_ = bits.sizeHeader()
		// all_default, extra_fields, integer 8-bit samples, modular 16 bit,
		// no extra channels, not xyb.
		for (count, value) in [(1, 0), (1, 0), (1, 0), (2, 0), (1, 1), (2, 0), (1, 0)] {
			#expect(bits.read(count) == value)
		}
		#expect(bits.read(1) == (iccProfile == nil ? 1 : 0))  // colour encoding all_default
		return bits
	}

	@Test("a non-default colour encoding keeps its enumerated fields")
	func unprofiledHeaderKeepsEnums() throws {
		for xyb in [true, false] {
			for gray in [true, false] {
				for tf in [TransferFunction.sRGB, .linear] {
					if !gray && tf == .sRGB { continue }
					var w = BitWriter()
					try ImageHeader.write(
						width: 64, height: 64, transferFunction: tf,
						xybEncoded: xyb,
						isGrayscale: gray, iccProfile: nil, to: &w)
					var bits = HeaderBits(bytes: w.take())
					#expect(bits.read(16) == 0x0AFF)
					_ = bits.sizeHeader()
					// all_default, extra_fields, 8-bit integer samples, modular 16 bit
					// (always set for XYB), no extra channels, xyb_encoded.
					let metadata: [(Int, UInt64)] = [
						(1, 0), (1, 0), (1, 0), (2, 0), (1, 1), (2, 0),
						(1, xyb ? 1 : 0),
					]
					for (count, value) in metadata {
						#expect(UInt64(bits.read(count)) == value)
					}
					#expect(
						bits.read(1) == 0, "not all default colour encoding"
					)
					let label = "xyb \(xyb) gray \(gray) \(tf)"
					#expect(bits.read(1) == 0, "\(label) want_icc")
					#expect(
						bits.read(2) == (gray ? 1 : 0),
						"\(label) colour space")
					#expect(bits.read(2) == 1, "\(label) D65")
					if !gray {
						#expect(
							bits.read(2) == 1, "\(label) sRGB primaries"
						)
					}
					#expect(bits.read(1) == 0, "\(label) no gamma")
					#expect(bits.read(2) == 2, "\(label) transfer selector")
					#expect(
						bits.read(4) == tf.enumValue - 2,
						"\(label) transfer")
					#expect(bits.read(2) == 1, "\(label) relative intent")
				}
			}
		}
	}

	/// ColorEncoding::VisitFields (color_encoding_internal.cc:151-158) sends
	/// colour_space even with want_icc, then skips every enum.
	@Test("a profile sets want_icc and the RGB colour space and nothing else")
	func iccHeaderSignalsWantICCAndRGB() throws {
		var bits = try Self.jpegHeaderBits(iccProfile: Self.displayP3())
		#expect(bits.read(1) == 1)  // want_icc
		#expect(bits.read(2) == 0)  // RGB
		#expect(bits.u64() == 0)  // no extensions
		#expect(bits.read(1) == 1)  // all default transform data
		#expect(bits.u64() == UInt64(ICCCodec.predict(try Self.displayP3().bytes).count))

		var plain = try Self.jpegHeaderBits(iccProfile: nil)
		#expect(plain.u64() == 0)  // no extensions
		#expect(plain.read(1) == 1)  // all default transform data
	}

	/// color_space comes from the profile (enum values RGB 0, Gray 1, Unknown 3), not from isGrayscale (color_encoding_internal.cc:151-159).
	@Test("a profile's derived colour space is written under want_icc")
	func iccHeaderWritesProfileColorSpace() throws {
		typealias Builder = ICCProfileTests.Builder
		var lab = Builder()
		lab.setHeader(16, Builder.ascii("Lab "))
		var cmyk = Builder()
		cmyk.setHeader(16, Builder.ascii("CMYK"))
		let profiles: [(ICCProfile, Int)] = [
			(try Self.displayP3(), 0),
			(try ICCProfile(validating: cmyk.bytes), 0),
			(
				try ICCProfile(
					validating: Builder.gray(kTRC: Builder.curv([0x0233])).bytes
				), 1
			),
			(try ICCProfile(validating: lab.bytes), 3),
		]
		for (profile, colorSpace) in profiles {
			for gray in [false, true] {
				var bits = try Self.jpegHeaderBits(
					iccProfile: profile, isGrayscale: gray)
				#expect(bits.read(1) == 1)  // want_icc
				#expect(
					bits.enumValue() == colorSpace,
					"profile \(colorSpace) gray \(gray)")
			}
		}
	}

	@Test("the coded ICC follows the transform data and precedes byte padding")
	func codedICCFollowsTransformDataBeforePadding() throws {
		let profile = try Self.displayP3()
		var bits = try Self.jpegHeaderBits(iccProfile: profile)
		_ = bits.read(1 + 2 + 2 + 1)
		var icc = BitWriter()
		ICCCodec.write(profile, to: &icc)
		#expect(icc.bitsWritten > 0)
		var expected = icc
		expected.zeroPadToByte()
		var coded = HeaderBits(bytes: expected.take())
		let header = (0..<icc.bitsWritten).map { _ in bits.read(1) }
		#expect(header == (0..<icc.bitsWritten).map { _ in coded.read(1) })
		#expect(bits.bytes.count == (bits.offset + 7) / 8)
		#expect(bits.read((8 - bits.offset % 8) % 8) == 0)
	}
}
