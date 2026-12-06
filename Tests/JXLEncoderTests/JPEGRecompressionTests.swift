import Testing

@testable import JXLEncoder

/// EXIF orientation read without a decoder, the portable recompression entry
/// point, and JPEG XL signature detection.
@Suite("Portable JPEG recompression")
struct PortableJPEGRecompressionTests {

	@Test(
		"Ordered RGB IDs and Adobe transform zero each select coefficient recompression",
	)
	func recognizedRGBRoutesRecompress() throws {
		let base = JPEGParserTests.withoutMarker(
			0xE0, in: try JPEGParserTests.fixture("small_444"))
		let adobe = JPEGParserTests.withMarker(
			0xEE, payload: JPEGParserTests.adobe(0), in: base)
		let ids = JPEGParserTests.withRGBIDs(base)
		for jpeg in [adobe, ids] {
			#expect(try JPEGParser.parse(jpeg).sourceIsRGB)
			let stream = try #require(Encoder.recompressJPEG(jpeg))
			#expect(JXLSignature.matches(stream))
		}
	}

	@Test(
		"RGB coefficient recompression requires 1×1 sampling for every component")
	func rgbRejectsSubsampling() throws {
		let subsampled = JPEGParserTests.withRGBIDs(
			JPEGParserTests.withoutMarker(
				0xE0, in: try JPEGParserTests.fixture("small_422")))
		let image = try JPEGParser.parse(subsampled)
		#expect(image.sourceIsRGB)
		#expect(throws: JPEGTranscode.TranscodeError.unsupportedSubsampling) {
			try JPEGTranscode(image)
		}
		#expect(Encoder.recompressJPEG(subsampled) == nil)

		let parsed = try JPEGParser.parse(try JPEGParserTests.fixture("small_444"))
		let repeated = JPEGImage(
			width: parsed.width,
			height: parsed.height,
			components: parsed.components.map {
				JPEGComponent(
					identifier: $0.identifier, horizontalSampling: 2,
					verticalSampling: 2, quantTableIndex: $0.quantTableIndex,
					blocksPerLine: $0.blocksPerLine,
					blocksPerColumn: $0.blocksPerColumn,
					coefficients: $0.coefficients)
			},
			quantTables: parsed.quantTables,
			restartInterval: parsed.restartInterval)
		var rgb = repeated
		rgb.sourceIsRGB = true
		#expect(throws: JPEGTranscode.TranscodeError.unsupportedSubsampling) {
			try JPEGTranscode(rgb)
		}
	}

	@Test(
		"DC boundary JPEGs recompress through the public API",
		arguments: [-1025, -1024, -1023, 1023, 1024]
	)
	func dcBoundaryRecompresses(dc: Int) throws {
		let data = Self.singleBlockJPEG(dc: dc)
		let image = try JPEGParser.parse(data)
		#expect(image.components[0].coefficients[0] == Int32(dc))
		#expect(image.components[0].coefficients.dropFirst().allSatisfy { $0 == 0 })
		let recompressed = try #require(Encoder.recompressJPEG(data))
		#expect(JXLSignature.matches(recompressed))
	}

	static func singleBlockJPEG(dc: Int) -> [UInt8] {
		func segment(_ marker: UInt8, _ payload: [UInt8]) -> [UInt8] {
			let length = payload.count + 2
			return [0xFF, marker, UInt8(length >> 8), UInt8(length & 0xFF)] + payload
		}

		func amplitude(_ value: Int, category: Int) -> [UInt8] {
			guard category > 0 else { return [] }
			let encoded = value >= 0 ? value : value + (1 << category) - 1
			return (0..<category).reversed().map { UInt8(encoded >> $0 & 1) }
		}

		let category = dc == 0 ? 0 : Int.bitWidth - abs(dc).leadingZeroBitCount
		var bits: [UInt8] = [0]
		bits += amplitude(dc, category: category)
		bits.append(0)  // AC EOB
		while !bits.count.isMultiple(of: 8) { bits.append(1) }
		var entropy: [UInt8] = []
		for start in stride(from: 0, to: bits.count, by: 8) {
			let byte = bits[start..<start + 8].reduce(UInt8(0)) { ($0 << 1) | $1 }
			entropy.append(byte)
			if byte == 0xFF { entropy.append(0) }
		}

		let quant = segment(0xDB, [0] + [UInt8](repeating: 1, count: 64))
		let frame = segment(0xC0, [8, 0, 8, 0, 8, 1, 1, 0x11, 0])
		let dcTable: [UInt8] =
			[0, 1] + [UInt8](repeating: 0, count: 15) + [UInt8(category)]
		let acTable: [UInt8] = [0x10, 1] + [UInt8](repeating: 0, count: 15) + [0]
		let huffman = segment(0xC4, dcTable + acTable)
		let scan = segment(0xDA, [1, 1, 0, 0, 63, 0])
		var jpeg: [UInt8] = [0xFF, 0xD8]
		jpeg.append(contentsOf: quant)
		jpeg.append(contentsOf: frame)
		jpeg.append(contentsOf: huffman)
		jpeg.append(contentsOf: scan)
		jpeg.append(contentsOf: entropy)
		jpeg.append(contentsOf: [0xFF, 0xD9])
		return jpeg
	}

	/// A JPEG APPn segment with the given marker byte and payload.
	static func appSegment(marker: UInt8 = 0xE1, _ payload: [UInt8]) -> [UInt8] {
		let length = payload.count + 2
		return [0xFF, marker, UInt8(length >> 8), UInt8(length & 0xFF)] + payload
	}

	/// Splices a segment immediately before the final EOI marker.
	static func insertingBeforeEOI(_ segment: [UInt8], in jpeg: [UInt8]) throws -> [UInt8] {
		let eoi = try #require(
			jpeg.indices.dropLast().last { jpeg[$0] == 0xFF && jpeg[$0 + 1] == 0xD9 })
		return Array(jpeg[..<eoi]) + segment + Array(jpeg[eoi...])
	}

	/// An APPn (default APP1) EXIF segment whose IFD0 holds only an orientation entry.
	static func exifSegment(orientation: Int, littleEndian: Bool, marker: UInt8 = 0xE1)
		-> [UInt8]
	{
		func u16(_ v: Int) -> [UInt8] {
			let bytes = [UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]
			return littleEndian ? bytes.reversed() : bytes
		}
		func u32(_ v: Int) -> [UInt8] {
			let bytes = [
				UInt8(v >> 24 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF),
				UInt8(v & 0xFF),
			]
			return littleEndian ? bytes.reversed() : bytes
		}
		var tiff: [UInt8] = littleEndian ? [0x49, 0x49] : [0x4D, 0x4D]
		tiff += u16(42) + u32(8)
		tiff += u16(1)  // one entry
		// Orientation: SHORT, count 1, value left-justified in the 4-byte field.
		tiff += u16(0x0112) + u16(3) + u32(1) + u16(orientation) + [0, 0]
		tiff += u32(0)  // no next IFD
		let payload: [UInt8] = [0x45, 0x78, 0x69, 0x66, 0, 0] + tiff
		return appSegment(marker: marker, payload)
	}

	/// A fixture JPEG with an EXIF segment spliced in straight after SOI.
	static func jpeg(orientation: Int?, littleEndian: Bool = false) throws -> [UInt8] {
		let source = try JPEGParserTests.fixture("small_444")
		guard let orientation else { return source }
		return Array(source[0..<2])
			+ exifSegment(orientation: orientation, littleEndian: littleEndian)
			+ Array(source[2...])
	}

	/// The codestream the container's `jxlp` boxes carry.
	static func codestream(_ container: [UInt8]) -> [UInt8]? {
		JXLContainerTests.boxes(container)
			.map(JXLContainerTests.codestream)
	}

	@Test("orientation reads in both byte orders", arguments: [false, true])
	func readsOrientation(littleEndian: Bool) throws {
		for orientation in 1...8 {
			let data = try Self.jpeg(
				orientation: orientation, littleEndian: littleEndian)
			#expect(JPEGParser.exifOrientation(data) == orientation)
		}
	}

	@Test("no EXIF reads as no orientation")
	func noExif() throws {
		#expect(JPEGParser.exifOrientation(try Self.jpeg(orientation: nil)) == nil)
	}

	@Test("malformed input reads as no orientation")
	func malformed() throws {
		let data = try Self.jpeg(orientation: 6)
		// Every truncation that cuts the EXIF segment short, and garbage.
		let segmentEnd = 2 + Self.exifSegment(orientation: 6, littleEndian: false).count
		for cut in 0..<segmentEnd {
			#expect(JPEGParser.exifOrientation(Array(data.prefix(cut))) == nil)
		}
		#expect(JPEGParser.exifOrientation([0x00, 0x01, 0x02]) == nil)
		#expect(JPEGParser.exifOrientation([0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF]) == nil)
	}

	@Test("an upright JPEG recompresses; no EXIF counts as upright")
	func uprightRecompresses() throws {
		let upright = try #require(Encoder.recompressJPEG(try Self.jpeg(orientation: 1)))
		let plain = try #require(Encoder.recompressJPEG(try Self.jpeg(orientation: nil)))
		#expect(upright.starts(with: JXLSignature.container))
		#expect(Self.codestream(upright) == Self.codestream(plain))
	}

	/// A recompressed JPEG declares the orientation its first Exif block does,
	/// as libjxl copies it into the image header (encode.cc:2245-2249), and the
	/// Exif itself still travels in its box.
	@Test("the source's Exif orientation is coded in the header", arguments: 1...8)
	func orientationCoded(orientation: Int) throws {
		let source = try Self.jpeg(orientation: orientation)
		let container = try #require(Encoder.recompressJPEG(source))
		let boxes = try #require(JXLContainerTests.boxes(container))
		let brob = try #require(boxes.first { $0.type == "brob" })
		#expect(Array(brob.contents.prefix(4)) == Array("Exif".utf8))
		let stream = try #require(Self.codestream(container))
		var bits = ImageHeaderTests.HeaderBits(bytes: stream)
		#expect(bits.read(16) == 0x0AFF)
		_ = bits.sizeHeader()
		#expect(bits.read(1) == 0)  // metadata all_default = 0 (JPEG YCbCr)
		let extraFields = bits.read(1)
		#expect(extraFields == (orientation == 1 ? 0 : 1))
		if orientation != 1 {
			#expect(bits.read(3) == orientation - 1)
			#expect(bits.read(1) == 0)  // have_intrinsic_size
			#expect(bits.read(1) == 0)  // have_preview
			#expect(bits.read(1) == 0)  // have_animation
		}
		// uint8, modular16=1, 0 ec, not xyb
		#expect(bits.read(1 + 2 + 1 + 2 + 1) == (1 << 3))
		#expect(bits.read(1) == 1)  // color_encoding all_default
		if orientation != 1 {
			#expect(bits.read(1) == 1)  // tone_mapping all_default
		}
		#expect(bits.u64() == 0)  // extensions
		#expect(bits.read(1) == 1)  // transform_data all_default
	}

	/// The public `encodeJPEG` carries the orientation too: upstream applies it
	/// whether or not reconstruction data is stored.
	@Test("encodeJPEG codes the orientation as recompressJPEG does")
	func encodeJPEGCodesOrientation() throws {
		for orientation in [1, 6] {
			let source = try Self.jpeg(orientation: orientation)
			let transcode = try JPEGTranscode(JPEGParser.parse(source))
			let bare = try Encoder.encodeJPEG(transcode)
			let container = try #require(Encoder.recompressJPEG(source))
			#expect(bare == Self.codestream(container))
			var bits = ImageHeaderTests.HeaderBits(bytes: bare)
			#expect(bits.read(16) == 0x0AFF)
			_ = bits.sizeHeader()
			#expect(bits.read(1) == 0)  // metadata all_default = 0
			#expect(bits.read(1) == (orientation == 1 ? 0 : 1))
			if orientation != 1 {
				#expect(bits.read(3) == orientation - 1)
			}
		}
	}

	/// The first Exif APP1 anywhere in the file decides, including one after
	/// the scan, and a first Exif without a readable orientation means 1 even
	/// when a later one has one (enc_jpeg_data.cc:374-392).
	@Test("the first Exif APP1 in the file decides the orientation")
	func firstExifInFileDecides() throws {
		let base = try JPEGParserTests.fixture("small_444")
		let exif6 = Self.exifSegment(orientation: 6, littleEndian: false)
		let exif3 = Self.exifSegment(orientation: 3, littleEndian: false)

		func codedOrientation(of jpeg: [UInt8]) throws -> Int {
			let container = try #require(Encoder.recompressJPEG(jpeg))
			let stream = try #require(Self.codestream(container))
			var bits = ImageHeaderTests.HeaderBits(bytes: stream)
			_ = bits.read(16)
			_ = bits.sizeHeader()
			_ = bits.read(1)
			return bits.read(1) == 1 ? bits.read(3) + 1 : 1
		}

		// Exif APP1 placed after SOS (before EOI): public pre-scan reader sees nil,
		// but the lossless encoder reads the whole file and codes 6.
		let afterSOS = try Self.insertingBeforeEOI(exif6, in: base)
		#expect(JPEGParser.exifOrientation(afterSOS) == nil)
		#expect(try codedOrientation(of: afterSOS) == 6)

		// First Exif has an invalid value (9), second Exif has 6 -> orientation 1.
		let invalidFirst =
			Array(base[0..<2])
			+ Self.exifSegment(orientation: 9, littleEndian: false)
			+ exif6
			+ Array(base[2...])
		#expect(try codedOrientation(of: invalidFirst) == 1)

		// First Exif has 6, second Exif has 3 -> first wins (6).
		let twoValid = Array(base[0..<2]) + exif6 + exif3 + Array(base[2...])
		#expect(try codedOrientation(of: twoValid) == 6)

		// Non-Exif APP1 (XMP) and empty "Exif\0\0" before a valid Exif (6) -> 6.
		let xmp = Self.appSegment(Array("http://ns.adobe.com/xap/1.0/\0<x/>".utf8))
		let emptyExif = Self.appSegment(Array("Exif\0\0".utf8))
		let prefixed = Array(base[0..<2]) + xmp + emptyExif + exif6 + Array(base[2...])
		#expect(try codedOrientation(of: prefixed) == 6)

		// An APP2 segment carrying Exif\0\0 is ignored by the APP1-only Exif check -> 1.
		let app2Exif = Self.exifSegment(orientation: 6, littleEndian: false, marker: 0xE2)
		let withAPP2 = Array(base[0..<2]) + app2Exif + Array(base[2...])
		#expect(try codedOrientation(of: withAPP2) == 1)
	}

	static let orientedHeaderFixtureReferences = Set([
		"Tests/JXLEncoderTests/Fixtures/orientation_6.header.bin"
	])

	/// The whole padded header, through the tone mapping and extensions, equals
	/// pinned cjxl's for an orientation-6 JPEG.
	@Test("an orientation-6 header matches pinned cjxl")
	func orientedHeaderMatchesPinnedCJXL() throws {
		let path = try #require(Self.orientedHeaderFixtureReferences.first)
		let filename = String(try #require(path.split(separator: "/").last))
		let parts = filename.split(separator: ".", maxSplits: 1).map(String.init)
		let source = try JPEGParserTests.fixture("orientation_6")
		let golden = try JPEGParserTests.fixture(parts[0], parts[1])
		let transcode = try JPEGTranscode(JPEGParser.parse(source))
		let header = try Self.headerBytes(transcode)
		#expect(header.count < golden.count)
		#expect(Array(golden.prefix(header.count)) == header)
		#expect(try Encoder.encodeJPEG(transcode).starts(with: header))
		let container = try #require(Encoder.recompressJPEG(source))
		#expect(try #require(Self.codestream(container)).starts(with: header))
	}

	@Test(
		"recompression wraps the codestream and its jbrd in the container",
		arguments: ["small_444", "hopper_420_restart", "jbrd_xmp", "display_p3_profile"])
	func recompressesIntoContainer(name: String) throws {
		let source = try JPEGParserTests.fixture(name)
		let transcode = try JPEGTranscode(JPEGParser.parse(source))
		let container = try #require(Encoder.recompressJPEG(source))
		#expect(container.starts(with: JXLSignature.container))
		let boxes = try #require(
			JXLContainerTests.boxes(container))
		#expect(JXLContainerTests.codestream(boxes) == (try Encoder.encodeJPEG(transcode)))
		#expect(
			boxes.first { $0.type == "jbrd" }?.contents
				== (try JPEGReconstruction(transcode)).jbrd)
		let types = boxes.map(\.type)
		#expect(types.first == "JXL ")
		#expect(Array(types.prefix(4)) == ["JXL ", "ftyp", "jxlp", "jbrd"])
		#expect(types.last == "jxlp")
		#expect(!types.contains("jxll"))
		let first = try #require(boxes.first { $0.type == "jxlp" })
		#expect(Array(first.contents.dropFirst(4)) == (try Self.headerBytes(transcode)))
	}

	@Test("non-JPEG and unsupported JPEG are declined")
	func declined() throws {
		#expect(Encoder.recompressJPEG([0x89, 0x50, 0x4E, 0x47]) == nil)
		#expect(
			Encoder.recompressJPEG(try JPEGParserTests.fixture("reject_arithmetic"))
				== nil)
	}

	@Test("JPEG XL signatures")
	func signatures() throws {
		let recompressed = try #require(
			Encoder.recompressJPEG(try Self.jpeg(orientation: nil)))
		#expect(JXLSignature.matches(recompressed))
		#expect(
			JXLSignature.matches([
				0x00, 0x00, 0x00, 0x0C, 0x4A, 0x58, 0x4C, 0x20, 0x0D, 0x0A, 0x87,
				0x0A, 0x00,
			]))
		#expect(!JXLSignature.matches(try Self.jpeg(orientation: nil)))
		#expect(!JXLSignature.matches([0xFF]))
		#expect(!JXLSignature.matches([]))
	}
}

extension PortableJPEGRecompressionTests {
	static func iccChunks(_ profile: [UInt8], chunkSize: Int = 65_519) -> [(UInt8, [UInt8])] {
		let starts = Array(stride(from: 0, to: profile.count, by: chunkSize))
		return starts.enumerated().map { index, start in
			(
				0xE2,
				Array("ICC_PROFILE\0".utf8) + [
					UInt8(index + 1), UInt8(starts.count),
				]
					+ profile[start..<min(start + chunkSize, profile.count)]
			)
		}
	}

	static func withoutICC(_ data: [UInt8]) -> [UInt8] {
		var data = data
		while JPEGParserTests.segmentOffset(data, marker: 0xE2) != nil {
			data = JPEGParserTests.withoutMarker(0xE2, in: data)
		}
		return data
	}

	/// Reads a codestream's image header up to the coded ICC's transformed
	/// size: (want_icc, color space, size), or nil size when want_icc is 0.
	static func colorSignal(_ stream: [UInt8]) -> (wantICC: Int, colorSpace: Int, size: UInt64?)
	{
		var bits = ImageHeaderTests.HeaderBits(bytes: stream)
		_ = bits.read(16)
		_ = bits.sizeHeader()
		_ = bits.read(1 + 1 + 1 + 2 + 1 + 2 + 1 + 1)
		let wantICC = bits.read(1)
		let colorSpace = bits.enumValue()
		guard wantICC == 1 else { return (wantICC, colorSpace, nil) }
		_ = bits.u64()
		_ = bits.read(1)
		return (wantICC, colorSpace, bits.u64())
	}

	static func headerBytes(_ transcode: JPEGTranscode) throws -> [UInt8] {
		let (bytes, headerByteCount) = try Encoder.encodeJPEGCodestream(transcode)
		return Array(bytes.prefix(headerByteCount))
	}

	/// The profile is signalled and coded in the header, and the frame after it
	/// is byte-identical to the ICC-stripped source's.
	static func expectProfiled(
		_ fixture: String, colorSpace: Int = 0,
		sourceLocation: SourceLocation = #_sourceLocation
	) throws {
		try expectProfiled(
			jpeg: try JPEGParserTests.fixture(fixture), colorSpace: colorSpace,
			sourceLocation: sourceLocation)
	}

	/// `jpeg` carries its profile in APP2 chunks.
	static func expectProfiled(
		jpeg: [UInt8], colorSpace: Int = 0,
		sourceLocation: SourceLocation = #_sourceLocation
	) throws {
		let image = try JPEGParser.parse(jpeg)
		let bytes = try #require(image.iccProfile, sourceLocation: sourceLocation)
		let transcode = try JPEGTranscode(image)
		#expect(transcode.iccProfile?.bytes == bytes, sourceLocation: sourceLocation)
		let stripped = try JPEGTranscode(JPEGParser.parse(Self.withoutICC(jpeg)))
		#expect(stripped.iccProfile == nil, sourceLocation: sourceLocation)
		let container = try #require(
			Encoder.recompressJPEG(jpeg), sourceLocation: sourceLocation)
		#expect(
			Self.codestream(container) == (try Encoder.encodeJPEG(transcode)),
			sourceLocation: sourceLocation)
		let header = try Self.headerBytes(transcode)
		let strippedHeader = try Self.headerBytes(stripped)
		let stream = try Encoder.encodeJPEG(transcode)
		let plain = try Encoder.encodeJPEG(stripped)
		#expect(JXLSignature.matches(stream), sourceLocation: sourceLocation)
		let signal = Self.colorSignal(stream)
		#expect(signal.wantICC == 1, sourceLocation: sourceLocation)
		#expect(signal.colorSpace == colorSpace, sourceLocation: sourceLocation)
		#expect(
			signal.size == UInt64(ICCCodec.predict(bytes).count),
			sourceLocation: sourceLocation)
		#expect(
			Self.colorSignal(plain).wantICC == 0, sourceLocation: sourceLocation
		)
		#expect(stream.starts(with: header), sourceLocation: sourceLocation)
		#expect(plain.starts(with: strippedHeader), sourceLocation: sourceLocation)
		#expect(
			stream.dropFirst(header.count)
				== plain.dropFirst(strippedHeader.count),
			sourceLocation: sourceLocation)
	}

	@Test("a YCbCr JPEG with an in-family profile recompresses")
	func profiledYCbCrRecompresses() throws {
		try Self.expectProfiled("display_p3_profile")
	}

	@Test("an RGB JPEG with an in-family profile recompresses")
	func profiledRGBRecompresses() throws {
		#expect(try JPEGParser.parse(JPEGParserTests.fixture("rgb_p3_profile")).sourceIsRGB)
		try Self.expectProfiled("rgb_p3_profile")
	}

	@Test("a profile split over two APP2 chunks recompresses")
	func multiChunkProfileRecompresses() throws {
		let jpeg = try JPEGParserTests.fixture("p3_random40000_profile_420")
		#expect(try #require(JPEGParser.parse(jpeg).iccProfile).count > 65_519)
		try Self.expectProfiled("p3_random40000_profile_420")
	}

	@Test("a profile past the kLZ77 switch recompresses")
	func greedyLZ77ProfileRecompresses() throws {
		try Self.expectProfiled("p3_desc1000_profile_420")
	}

	@Test("a profile libjxl's ICC reader would reject declines to nil")
	func overcompressedProfileDeclines() throws {
		for fixture in [
			"p3_desc3300_profile_420", "p3_ratio_below_420", "p3_ratio_late_420",
		] {
			let jpeg = try JPEGParserTests.fixture(fixture)
			let image = try JPEGParser.parse(jpeg)
			#expect(try #require(image.iccProfile).count > 65_519, "\(fixture)")
			let transcode = try JPEGTranscode(image)
			#expect(throws: EncoderError.unsupportedICCProfile) {
				try Encoder.encodeJPEG(transcode)
			}
			#expect(Encoder.recompressJPEG(jpeg) == nil, "\(fixture)")
		}
	}

	@Test("a profile just inside the reader's compression limit recompresses")
	func profileJustInsideReaderLimitRecompresses() throws {
		try Self.expectProfiled("p3_ratio_above_420")
	}

	@Test("a small profile whose coded ICC enables optimal LZ77 recompresses")
	func lz77ProfileRecompresses() throws {
		try Self.expectProfiled("p3_desc4_profile")
	}

	@Test("a nonempty profile outside the family falls back to nil")
	func invalidProfileFallsBack() throws {
		for name in ["small_444", "rgb_color"] {
			let jpeg = JPEGParserTests.withMarkers(
				Self.iccChunks([0xAB]), in: try JPEGParserTests.fixture(name))
			let image = try JPEGParser.parse(jpeg)
			#expect(image.iccProfile == [0xAB])
			#expect(throws: JPEGTranscode.TranscodeError.unsupportedColorInterpretation)
			{
				try JPEGTranscode(image)
			}
			#expect(Encoder.recompressJPEG(jpeg) == nil)
		}
	}

	/// libjxl would type such chunks without a profile to refill them from, so
	/// no reconstructable container exists and the pixel path takes over.
	@Test("a malformed chunk set is declined")
	func malformedAssemblyDeclined() throws {
		let profile = try ICCCodecTests.displayP3()
		let halves = Self.iccChunks(profile, chunkSize: (profile.count + 1) / 2)
		for name in ["small_444", "rgb_color", "hopper_gray_odd"] {
			let source = try JPEGParserTests.fixture(name)
			#expect(Encoder.recompressJPEG(source) != nil)
			for chunks in [
				[halves[1], halves[0]], [halves[0]], [halves[0], halves[0]],
			] {
				let jpeg = JPEGParserTests.withMarkers(chunks, in: source)
				#expect(try JPEGParser.parse(jpeg).iccProfile == nil)
				#expect(Encoder.recompressJPEG(jpeg) == nil)
			}
		}
	}

	@Test("an empty assembled profile recompresses as unprofiled")
	func emptyProfileRecompressesUnprofiled() throws {
		for name in ["small_444", "rgb_color", "hopper_gray_odd"] {
			let source = try JPEGParserTests.fixture(name)
			let unprofiled = try #require(Encoder.recompressJPEG(source))
			let jpeg = JPEGParserTests.withMarkers(Self.iccChunks([]), in: source)
			#expect(try JPEGParser.parse(jpeg).iccProfile == nil)
			#expect(Encoder.recompressJPEG(jpeg) == unprofiled)
			let codestream = try #require(Self.codestream(unprofiled))
			#expect(Self.colorSignal(codestream).wantICC == 0)
		}
	}

	/// A grey JPEG carries the profile verbatim and signals its derived colour space (enc_jpeg_data.cc:197-213).
	@Test("a grayscale JPEG with an admitted profile recompresses")
	func grayscaleProfileRecompresses() throws {
		typealias Builder = ICCProfileTests.Builder
		let gray = try JPEGParserTests.fixture("hopper_gray_odd")
		let family: [([UInt8], Int)] = [
			(try ICCCodecTests.displayP3(), 0),
			(Builder.gray(kTRC: Builder.curv([0x0233])).bytes, 1),
		]
		for (profile, colorSpace) in family {
			let jpeg = JPEGParserTests.withMarkers(Self.iccChunks(profile), in: gray)
			#expect(try JPEGParser.parse(jpeg).iccProfile == profile)
			try Self.expectProfiled(jpeg: jpeg, colorSpace: colorSpace)
		}
	}

	/// libjxl's JPEG path has no channel-count check (encode.cc:2199-2219), so a
	/// grey JPEG with an RGB or CMYK-space profile and a colour JPEG with a Gray
	/// profile recompress. The header takes the profile's colour space, and the
	/// frame keeps the JPEG's own channel meaning.
	@Test("a component count that mismatches the profile follows upstream")
	func mismatchedComponentCountFollowsUpstream() throws {
		typealias Builder = ICCProfileTests.Builder
		var cmyk = Builder()
		cmyk.setHeader(16, Builder.ascii("CMYK"))
		var lab = Builder()
		lab.setHeader(16, Builder.ascii("Lab "))
		let gray = try JPEGParserTests.fixture("hopper_gray_odd")
		let colour = try JPEGParserTests.fixture("rgb_color")
		let cases: [(source: [UInt8], profile: [UInt8], colorSpace: Int)] = [
			(gray, try ICCCodecTests.displayP3(), 0),
			(gray, cmyk.bytes, 0),
			(colour, Builder.gray(kTRC: Builder.curv([0x0233])).bytes, 1),
			(colour, cmyk.bytes, 0),
			(colour, lab.bytes, 3),
		]
		for testCase in cases {
			let jpeg = JPEGParserTests.withMarkers(
				Self.iccChunks(testCase.profile), in: testCase.source)
			try Self.expectProfiled(jpeg: jpeg, colorSpace: testCase.colorSpace)
		}
	}

	/// Malformed-LUT and HDR cicp profiles decline, while v2, sampled-curve, SDR cicp, Gray and valid lookup-table profiles recompress.
	@Test("malformed-LUT and HDR cicp profiles fall back to nil")
	func lutAndHDRProfilesFallBack() throws {
		typealias Builder = ICCProfileTests.Builder
		var lut = Builder()
		lut.setTag("A2B0", ICCProfileTests.malformedTable("mAB "))
		var validLUT = Builder()
		validLUT.setTag(
			"A2B0", ICCProfileTests.matrixTable(columns: ICCProfileTests.srgbColumns))
		var pq = Builder()
		pq.setTag("cicp", Builder.cicp(9, 16))
		var hlg = Builder.gray(kTRC: Builder.curv([0x0233]))
		hlg.setTag("cicp", Builder.cicp(9, 18))
		var declinedPQ = Builder()
		declinedPQ.setTag("cicp", Builder.cicp(9, 16, matrix: 1))
		var v2 = Builder()
		v2.setHeader(8, [2, 0x10, 0, 0])
		var sampled = Builder()
		sampled.setTRCs(Builder.curv([0, 0x8000, 0xFFFF]))
		var sdr = Builder()
		sdr.setTag("cicp", Builder.cicp(1, 13))
		let declined = [lut, pq, hlg, declinedPQ].map(\.bytes)
		let admitted = [
			v2, sampled, sdr, Builder.gray(kTRC: Builder.curv([0x0233])), validLUT,
		].map(\.bytes)
		for name in ["small_444", "rgb_color", "hopper_gray_odd"] {
			let source = try JPEGParserTests.fixture(name)
			for profile in declined {
				let jpeg = JPEGParserTests.withMarkers(
					Self.iccChunks(profile), in: source)
				#expect(try JPEGParser.parse(jpeg).iccProfile == profile)
				#expect(Encoder.recompressJPEG(jpeg) == nil)
			}
			for profile in admitted {
				let jpeg = JPEGParserTests.withMarkers(
					Self.iccChunks(profile), in: source)
				#expect(Encoder.recompressJPEG(jpeg) != nil)
			}
		}
	}
}
