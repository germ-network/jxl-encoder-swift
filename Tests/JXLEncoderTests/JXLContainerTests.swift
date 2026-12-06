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

	static let exifPayload: [UInt8] = Array(1...20)
	static let xmpPayload = Array("<x:xmpmeta/>".utf8)
	static let exifTag = Array("Exif\0\0".utf8)
	static let xmpTag = Array("http://ns.adobe.com/xap/1.0/\0".utf8)

	/// A reconstruction for `small_444` with the given APP1 payloads spliced in.
	static func reconstruction(
		app1 payloads: [[UInt8]] = []
	) throws -> JPEGReconstruction {
		let source =
			payloads.isEmpty
			? try JPEGParserTests.fixture("small_444") : try jpeg(withAPP1: payloads)
		return try JPEGReconstruction(JPEGTranscode(JPEGParser.parse(source)))
	}

	static let header: [UInt8] = [1, 2, 3]
	static let frame: [UInt8] = [4, 5, 6, 7]

	static func container(
		_ reconstruction: JPEGReconstruction, level10: Bool = false
	) -> [Box]? {
		boxes(
			Array(
				JXLContainer.jpegReconstruction(
					header: header[...], frame: frame[...],
					reconstruction: reconstruction, requiresLevel10: level10
				).dropFirst(JXLSignature.container.count)))
	}

	static func brotliStream(_ box: Box?) -> [UInt8]? {
		box.map { Array($0.contents.dropFirst(4)) }
	}

	static var bothMetadata: [[UInt8]] {
		[exifTag + exifPayload, xmpTag + xmpPayload]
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
		let plain = try Self.reconstruction()
		#expect(Self.container(plain)?.map(\.type) == ["ftyp", "jxlp", "jbrd", "jxlp"])
		let leveled = try #require(Self.container(plain, level10: true))
		#expect(leveled.map(\.type) == ["ftyp", "jxll", "jxlp", "jbrd", "jxlp"])
		#expect(leveled[1].contents == [10])
		let full = JXLContainer.jpegReconstruction(
			header: Self.header[...], frame: Self.frame[...],
			reconstruction: plain, requiresLevel10: true)
		#expect(full.starts(with: JXLSignature.container))
	}

	@Test("boxes run signature, ftyp, jxlp, jbrd, Exif, xml, jxlp")
	func boxOrder() throws {
		let ftyp = [UInt8](
			[0, 0, 0, 0x14] + Array("ftypjxl ".utf8) + [0, 0, 0, 0] + Array("jxl ".utf8)
		)
		let bytes = JXLContainer.jpegReconstruction(
			header: Self.header[...], frame: Self.frame[...],
			reconstruction: try Self.reconstruction(), requiresLevel10: false)
		#expect(
			bytes.dropFirst(JXLSignature.container.count).starts(with: ftyp))
		let exifOnly = try JPEGParserTests.fixture("hopper_420_restart")
		let reconstructions = [
			(try Self.reconstruction(), ["ftyp", "jxlp", "jbrd", "jxlp"]),
			(
				try JPEGReconstruction(JPEGTranscode(JPEGParser.parse(exifOnly))),
				["ftyp", "jxlp", "jbrd", "brob", "jxlp"]
			),
			(
				try JPEGReconstruction(
					JPEGTranscode(
						JPEGParser.parse(
							JPEGParserTests.fixture("jbrd_xmp")))),
				["ftyp", "jxlp", "jbrd", "brob", "jxlp"]
			),
			(
				try Self.reconstruction(app1: Self.bothMetadata),
				["ftyp", "jxlp", "jbrd", "brob", "brob", "jxlp"]
			),
			(
				try Self.reconstruction(app1: [Self.xmpTag]),
				["ftyp", "jxlp", "jbrd", "jxlp"]
			),
		]
		for (reconstruction, order) in reconstructions {
			#expect(Self.container(reconstruction)?.map(\.type) == order)
		}
		let both = try #require(
			Self.container(try Self.reconstruction(app1: Self.bothMetadata)))
		#expect(both[3].contents.prefix(4) == Array("Exif".utf8)[...])
		#expect(both[4].contents.prefix(4) == Array("xml ".utf8)[...])
	}

	@Test("the jxlp boxes are counted 0 then last, and rejoin to the codestream")
	func jxlpSplit() throws {
		let boxes = try #require(Self.container(try Self.reconstruction()))
		let parts = boxes.filter { $0.type == "jxlp" }
		#expect(parts.count == 2)
		#expect(parts[0].contents == [0, 0, 0, 0] + Self.header)
		#expect(parts[1].contents == [0x80, 0, 0, 1] + Self.frame)
		#expect(Self.codestream(boxes) == Self.header + Self.frame)
		#expect(
			boxes.first { $0.type == "jbrd" }?.contents
				== (try Self.reconstruction()).jbrd)
	}

	@Test("Exif travels in a brob box with a zero TIFF offset ahead of the payload")
	func exifBox() throws {
		let boxes = try #require(
			Self.container(try Self.reconstruction(app1: Self.bothMetadata)))
		let brob = try #require(boxes.first { $0.type == "brob" })
		#expect(brob.contents.prefix(4) == Array("Exif".utf8)[...])
		#expect(
			Self.brotliStream(brob)
				== BrotliEncoder.compress([0, 0, 0, 0] + Self.exifPayload))
	}

	@Test("XMP travels in a brob xml box, and an empty payload writes none")
	func xmpBox() throws {
		let boxes = try #require(
			Self.container(try Self.reconstruction(app1: Self.bothMetadata)))
		let xml = try #require(boxes.last { $0.type == "brob" })
		#expect(xml.contents.prefix(4) == Array("xml ".utf8)[...])
		#expect(Self.brotliStream(xml) == BrotliEncoder.compress(Self.xmpPayload))
		let bare = try #require(
			Self.container(try Self.reconstruction(app1: [Self.xmpTag])))
		#expect(!bare.contains { $0.type == "brob" })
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
			"small_444", "orientation_6", "cfl_endpoint_444", "semantic/jpeg_flat_444",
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
			"icc_srgb_v2_curv", "icc_rec2020_g24_v4", "icc_cicp_srgb",
			"icc_sgrey_v4_gray", "icc_sgrey_v2_curv_gray", "icc_sgrey_v4_on_colour",
			"icc_srgb_v2_on_gray", "icc_cmyk_lut", "icc_lut_mab_lab", "icc_lut_mab_xyz",
			"icc_lut_mft2_lab", "icc_lut_mft1_xyz", "icc_lut_rgb_4in", "icc_lut_2clr",
			"icc_lut_gray_lab", "icc_b2a_matrix",
			"icc_pq_hlg_rec2020_pq_unscaled", "icc_pq_hlg_rgb_e_srgb_pq_perturbed",
			"entropy/tree_jpeg_flower_1024", "entropy/tree_jpeg_prop0_512x256",
			"entropy/tree_jpeg_prop0_depth2_512x256",
			"entropy/tree_jpeg_prop9_512x256", "entropy/tree_jpeg_prop9_1024x512",
			"entropy/tree_jpeg_prop9_768x768", "entropy/tree_jpeg_prop15_512x256",
			"entropy/tree_jpeg_prop15_768x768", "entropy/tree_jpeg_ndc2_2304x256",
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

		/// Whether `binary --version` names a djxl 0.7 release.
		static func isDJXL07(_ binary: String) -> Bool {
			let process = Process()
			process.executableURL = URL(fileURLWithPath: binary)
			process.arguments = ["--version"]
			let output = Pipe()
			process.standardOutput = output
			process.standardError = FileHandle.nullDevice
			guard (try? process.run()) != nil else { return false }
			let text = output.fileHandleForReading.readDataToEndOfFile()
			process.waitUntilExit()
			return String(decoding: text, as: UTF8.self).hasPrefix("djxl v0.7.")
		}

		@Test(
			"djxl rebuilds each acceptance JPEG byte for byte",
			.enabled(if: ExternalDecoder.binary(variable: "DJXL_REFERENCE") != nil),
			arguments: acceptance)
		func reconstructsByteForByte(name: String) throws {
			let binary = try #require(
				ExternalDecoder.binary(variable: "DJXL_REFERENCE"))
			let source = try JPEGParserTests.fixture(name)
			let container = try #require(Encoder.recompressJPEG(source))
			withKnownIssue(
				"""
				djxl 0.7.x decodes this source's own cjxl output to pixels too; \
				the pinned djxl rebuilds it exactly
				"""
			) {
				#expect(
					(try? Self.reconstruct(container, binary: binary)) == source
				)
			} when: {
				name == "jbrd_empty_dht" && Self.isDJXL07(binary)
			}
		}

		/// djxl, which shares no code with the writer, displays an orientation-6
		/// recompression rotated: its pixel output swaps width and height, and
		/// the JPEG it rebuilds is still the source byte for byte.
		@Test(
			"djxl applies the coded orientation and still rebuilds the source",
			.enabled(if: ExternalDecoder.binary(variable: "DJXL_REFERENCE") != nil))
		func appliesCodedOrientation() throws {
			let binary = try #require(
				ExternalDecoder.binary(variable: "DJXL_REFERENCE"))
			let source = try JPEGParserTests.fixture("orientation_6")
			let parsed = try JPEGParser.parse(source)
			let container = try #require(Encoder.recompressJPEG(source))
			#expect(try Self.reconstruct(container, binary: binary) == source)

			let directory = FileManager.default.temporaryDirectory
				.appendingPathComponent("djxl-orient-\(UUID().uuidString)")
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			defer { try? FileManager.default.removeItem(at: directory) }
			let input = directory.appendingPathComponent("in.jxl")
			let output = directory.appendingPathComponent("out.ppm")
			try Data(container).write(to: input)
			let process = Process()
			process.executableURL = URL(fileURLWithPath: binary)
			process.arguments = [input.path, output.path]
			process.standardOutput = FileHandle.nullDevice
			process.standardError = FileHandle.nullDevice
			try process.run()
			process.waitUntilExit()
			#expect(process.terminationStatus == 0)

			let ppm = [UInt8](try Data(contentsOf: output))
			var tokens: [String] = []
			var index = 0
			while tokens.count < 4, index < ppm.count {
				let b = ppm[index]
				if b == UInt8(ascii: "#") {
					while index < ppm.count, ppm[index] != UInt8(ascii: "\n") {
						index += 1
					}
					continue
				}
				if b == UInt8(ascii: " ") || b == UInt8(ascii: "\n")
					|| b == UInt8(ascii: "\r") || b == UInt8(ascii: "\t")
				{
					index += 1
					continue
				}
				let start = index
				while index < ppm.count {
					let c = ppm[index]
					if c == UInt8(ascii: " ") || c == UInt8(ascii: "\n")
						|| c == UInt8(ascii: "\r")
						|| c == UInt8(ascii: "\t")
					{
						break
					}
					index += 1
				}
				tokens.append(String(decoding: ppm[start..<index], as: UTF8.self))
			}
			#expect(tokens.count == 4)
			#expect(tokens[0] == "P6")
			#expect(Int(tokens[1]) == parsed.height)
			#expect(Int(tokens[2]) == parsed.width)
		}

		@Test("the acceptance list is exactly the bundled fixtures recompression accepts")
		func acceptanceIsComplete() throws {
			let root = try #require(Bundle.module.resourceURL)
				.appendingPathComponent("Fixtures")
			var accepted: Set<String> = []
			var bundled = 0
			for path in try FileManager.default.subpathsOfDirectory(atPath: root.path)
			where path.hasSuffix(".jpg") {
				bundled += 1
				let source = [UInt8](
					try Data(contentsOf: root.appendingPathComponent(path)))
				if Encoder.recompressJPEG(source) != nil {
					accepted.insert(String(path.dropLast(".jpg".count)))
				}
			}
			#expect(bundled > Self.acceptance.count)
			#expect(accepted == Set(Self.acceptance))
		}

		@Test(
			"djxl rebuilds spliced Exif with XMP, and a bare XMP tag, byte for byte",
			.enabled(if: ExternalDecoder.binary(variable: "DJXL_REFERENCE") != nil))
		func reconstructsSplicedMetadata() throws {
			let binary = try #require(
				ExternalDecoder.binary(variable: "DJXL_REFERENCE"))
			for payloads in [
				JXLContainerTests.bothMetadata, [JXLContainerTests.xmpTag],
			] {
				let source = try JXLContainerTests.jpeg(withAPP1: payloads)
				let container = try #require(Encoder.recompressJPEG(source))
				#expect(try Self.reconstruct(container, binary: binary) == source)
			}
		}
	}
#endif
