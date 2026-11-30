import Foundation
import Testing

@testable import JXLEncoder

/// The container libjxl writes around a recompressed JPEG: its boxes, their
/// order, and the codestream split that feeds them.
@Suite("JPEG XL container")
struct JXLContainerTests {
	struct Box: Equatable {
		var type: String
		var contents: [UInt8]
	}

	/// Splits `bytes` into top-level boxes; nil if a header or size is malformed.
	static func boxes(_ bytes: [UInt8]) -> [Box]? {
		var result: [Box] = []
		var offset = 0
		while offset < bytes.count {
			guard bytes.count - offset >= 8 else { return nil }
			let size = bytes[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) }
			guard size >= 8, offset + size <= bytes.count else { return nil }
			let type = String(decoding: bytes[offset + 4..<offset + 8], as: UTF8.self)
			result.append(
				Box(type: type, contents: Array(bytes[offset + 8..<offset + size])))
			offset += size
		}
		return result
	}

	/// The codestream the `jxlp` boxes carry, after their 4-byte counters.
	static func codestream(_ boxes: [Box]) -> [UInt8] {
		boxes.filter { $0.type == "jxlp" }.flatMap { $0.contents.dropFirst(4) }
	}

	/// `small_444` with APP1 segments spliced in straight after SOI.
	static func jpeg(withAPP1 payloads: [[UInt8]]) throws -> [UInt8] {
		let source = try JPEGParserTests.fixture("small_444")
		let segments = payloads.flatMap { payload -> [UInt8] in
			let length = payload.count + 2
			return [0xFF, 0xE1, UInt8(length >> 8), UInt8(length & 0xFF)] + payload
		}
		return Array(source[0..<2]) + segments + Array(source[2...])
	}

	@Test("a box is its big-endian size with the header, its type, then its contents")
	func boxHeader() throws {
		#expect(
			JXLContainer.box(.jbrd, [1, 2, 3])
				== [0, 0, 0, 11, 0x6A, 0x62, 0x72, 0x64, 1, 2, 3])
		#expect(JXLContainer.box(.xml, []) == [0, 0, 0, 8, 0x78, 0x6D, 0x6C, 0x20])
		let multiByte = JXLContainer.box(.jxlp, [UInt8](repeating: 7, count: 300))
		#expect(multiByte.prefix(8) == [0, 0, 1, 52, 0x6A, 0x78, 0x6C, 0x70])
		#expect(multiByte.count == 308)
		#expect(JXLContainerTests.boxes(multiByte)?.first?.contents.count == 300)
	}

	@Test("level 10 is required past 2^18 a side, 2^28 pixels or a 2^22-byte profile")
	func level10Rule() throws {
		let side = 1 << 18
		func level10(_ w: Int, _ h: Int, _ icc: Int) -> Bool {
			JXLContainer.requiresLevel10(width: w, height: h, iccByteCount: icc)
		}
		#expect(!level10(side, 1, 0))
		#expect(level10(side + 1, 1, 0))
		#expect(!level10(1, side, 0))
		#expect(level10(1, side + 1, 0))
		#expect(!level10(16384, 16384, 0))
		#expect(level10(16384, 16385, 0))
		#expect(!level10(640, 480, 1 << 22))
		#expect(level10(640, 480, (1 << 22) + 1))
	}

	@Test("jxll(10) follows ftyp only when level 10 is required")
	func jxllBox() throws {
		Issue.record("pending")
	}

	@Test("boxes run signature, ftyp, jxlp, jbrd, Exif, xml, jxlp")
	func boxOrder() throws {
		Issue.record("pending")
	}

	@Test("the jxlp boxes are counted 0 then last, and rejoin to the codestream")
	func jxlpSplit() throws {
		Issue.record("pending")
	}

	@Test("Exif travels in a brob box with a zero TIFF offset ahead of the payload")
	func exifBox() throws {
		Issue.record("pending")
	}

	@Test("XMP travels in a brob xml box, and an empty payload writes none")
	func xmpBox() throws {
		Issue.record("pending")
	}
}

@Suite("JPEG codestream header split")
struct JPEGCodestreamSplitTests {
	@Test(
		"the header part is the image header alone, and the whole is encodeJPEG's output",
		arguments: ["small_444", "display_p3_profile", "hopper_gray_odd"])
	func headerPart(name: String) throws {
		let transcode = try JPEGTranscode(
			JPEGParser.parse(JPEGParserTests.fixture(name)))
		let split = try Encoder.encodeJPEGCodestream(transcode)
		var writer = BitWriter()
		try ImageHeader.write(
			width: transcode.width, height: transcode.height,
			transferFunction: .sRGB, xybEncoded: false,
			isGrayscale: transcode.isGrayscale,
			iccProfile: transcode.iccProfile, to: &writer)
		let headerBits = writer.bitsWritten
		try Encoder.encodeJPEGFrame(
			transcode, loopFilter: .init(gaborish: false, epfIterations: 0),
			writer: &writer)
		writer.zeroPadToByte()
		#expect(headerBits == split.headerByteCount * 8)
		#expect(split.bytes == writer.take())
		#expect(split.headerByteCount < split.bytes.count)
		#expect(split.bytes == (try Encoder.encodeJPEG(transcode)))
		#expect((name == "display_p3_profile") == (transcode.iccProfile != nil))
	}
}

#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	/// djxl rebuilds the source JPEG from Swift's container, for every committed
	/// fixture recompressJPEG accepts (small_411 and the profiles libjxl's ICC
	/// reader would reject decline). The binary comes only from
	/// `DJXL_REFERENCE`, never from PATH; djxl silently falls back to a pixel
	/// JPEG when reconstruction fails, so only byte equality counts.
	@Suite("JPEG reconstruction by djxl")
	struct DJXLReconstructionTests {
		static let acceptance = [
			"small_444", "cfl_endpoint_444", "semantic/jpeg_flat_444",
			"scan_420_111", "scan_420_111_restart", "scan_420_111_dqt_canonical",
			"scan_420_111_dqt_redefined", "hopper_420_odd", "hopper_420_restart",
			"hopper_420_sof1", "semantic/jpeg_flower_513x267_420",
			"small_422", "scan_422_21",
			"small_440", "scan_440_12", "semantic/jpeg_flower_513x267_440",
			"hopper_gray_odd", "hopper_gray_2x2_odd",
			"rgb_color", "rgb_coded_dc",
			"display_p3_profile", "p3_desc4_profile", "p3_desc1000_profile_420",
			"rgb_p3_profile", "p3_random40000_profile_420", "p3_ratio_above_420",
			"semantic/distinct_quant_tables", "ac_entropy_jpeg_2x1", "cfl_tile_65x8",
			"jbrd_ah_al", "jbrd_com", "jbrd_custom_gray_id", "jbrd_custom_ids",
			"jbrd_dht_x3", "jbrd_dht_x7", "jbrd_dqt_repeated", "jbrd_dri_zero",
			"jbrd_empty_dht", "jbrd_fill", "jbrd_merged_tables", "jbrd_selectors",
			"jbrd_tail", "jbrd_tail_300", "jbrd_tail_70000", "jbrd_xmp",
			"jbrd_zero_pad_zrl", "jbrd_zrl_gaps", "jbrd_zrl_many",
		]

		/// Writes `jxl` to a file, runs `binary in.jxl out.jpg`, and returns
		/// the JPEG it wrote.
		static func reconstruct(_ jxl: [UInt8], binary: String) throws -> [UInt8] {
			let directory = FileManager.default.temporaryDirectory
				.appendingPathComponent("djxl-\(UUID().uuidString)")
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			defer { try? FileManager.default.removeItem(at: directory) }
			let input = directory.appendingPathComponent("in.jxl")
			let output = directory.appendingPathComponent("out.jpg")
			try Data(jxl).write(to: input)
			let process = Process()
			process.executableURL = URL(fileURLWithPath: binary)
			process.arguments = [input.path, output.path]
			process.standardOutput = FileHandle.nullDevice
			process.standardError = FileHandle.nullDevice
			try process.run()
			process.waitUntilExit()
			guard process.terminationStatus == 0 else {
				throw ExternalDecoder.DecoderFailure(
					status: process.terminationStatus)
			}
			return [UInt8](try Data(contentsOf: output))
		}

		@Test(
			"djxl rebuilds each acceptance JPEG byte for byte",
			.enabled(if: ExternalDecoder.binary(variable: "DJXL_REFERENCE") != nil),
			arguments: acceptance)
		func reconstructsByteForByte(name: String) throws {
			Issue.record("pending")
		}

		@Test("the acceptance list is exactly the bundled fixtures recompression accepts")
		func acceptanceIsComplete() throws {
			Issue.record("pending")
		}

		@Test(
			"djxl rebuilds spliced Exif with XMP, and a bare XMP tag, byte for byte",
			.enabled(if: ExternalDecoder.binary(variable: "DJXL_REFERENCE") != nil))
		func reconstructsSplicedMetadata() throws {
			Issue.record("pending")
		}
	}
#endif
