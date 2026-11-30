import Foundation
import Testing

@testable import JXLEncoder

/// The parser keeps every fact libjxl `JPEGData` records, each pinned on a
/// fixture or a byte-level edit that exercises it.
@Suite("JPEG reconstruction retention")
struct JPEGReconstructionRetentionTests {
	static func parse(_ name: String) throws -> JPEGImage {
		try JPEGParser.parse(JPEGParserTests.fixture(name))
	}

	@Test("marker order lists every marker after SOI, with 0xFF for skipped bytes")
	func markerOrderListsEveryMarker() throws {
		let plain = try Self.parse("small_444")
		#expect(
			plain.reconstruction.markerOrder
				== [0xE0, 0xDB, 0xDB, 0xC0, 0xC4, 0xC4, 0xC4, 0xC4, 0xDA, 0xD9])
		let filled = try Self.parse("jbrd_fill")
		#expect(
			filled.reconstruction.markerOrder
				== [
					0xE0, 0xFF, 0xDB, 0xDB, 0xC0, 0xFF, 0xC4, 0xC4, 0xC4, 0xC4,
					0xDA, 0xD9,
				])
		// A standalone RST between headers is a marker of its own; the restart
		// markers inside the scan are not.
		var withRST = try JPEGParserTests.fixture("small_444")
		withRST.insert(contentsOf: [0xFF, 0xD0], at: 2)
		#expect(
			try JPEGParser.parse(withRST).reconstruction.markerOrder.prefix(3)
				== [0xD0, 0xE0, 0xDB])
		let restarts = try Self.parse("hopper_420_restart")
		#expect(
			!restarts.reconstruction.markerOrder.contains { (0xD0...0xD7).contains($0) }
		)
	}

	@Test("inter-marker data keeps each skipped run, fill bytes included")
	func interMarkerDataKeepsSkippedRuns() throws {
		#expect(try Self.parse("small_444").reconstruction.interMarkerData.isEmpty)
		#expect(
			try Self.parse("jbrd_fill").reconstruction.interMarkerData
				== [[0xFF, 0xFF], [0x00, 0xAA, 0x55]])
		// Bytes between a scan's last used byte and the next marker are a run too.
		var afterScan = try JPEGParserTests.fixture("small_444")
		afterScan.insert(contentsOf: [0x00, 0xAA], at: afterScan.count - 2)
		let parsed = try JPEGParser.parse(afterScan).reconstruction
		#expect(parsed.markerOrder.suffix(3) == [0xDA, 0xFF, 0xD9])
		#expect(parsed.interMarkerData == [[0x00, 0xAA]])
	}

	@Test("tail data keeps the bytes after EOI")
	func tailDataKeepsBytesAfterEOI() throws {
		#expect(try Self.parse("small_444").reconstruction.tailData.isEmpty)
		#expect(
			try Self.parse("jbrd_tail").reconstruction.tailData
				== [0xDE, 0xAD, 0xBE, 0xEF, 0x00])
	}

	@Test("APP and COM segments keep marker, length and payload in file order")
	func appAndCOMSegmentsKeepWireBytes() throws {
		let plain = try JPEGParserTests.fixture("small_444")
		let jfif = Array(plain[3..<20])
		#expect(try JPEGParser.parse(plain).reconstruction.appData == [jfif])
		#expect(try JPEGParser.parse(plain).reconstruction.comData.isEmpty)

		let comment = try Self.parse("jbrd_com").reconstruction
		let text = Array("jbrd fixture comment".utf8)
		#expect(comment.comData == [[0xFE, 0x00, UInt8(text.count + 2)] + text])
		#expect(comment.appData == [jfif])

		let xmp = try Self.parse("jbrd_xmp").reconstruction
		#expect(xmp.appData.map(\.first) == [0xE0, 0xE1])
		#expect(
			xmp.appData[1].dropFirst(3).starts(
				with: Array("http://ns.adobe.com/xap/1.0/\0".utf8)))

		// Every APPn segment of a camera file is kept, in marker order, with the
		// length bytes naming its extent.
		let camera = try Self.parse("hopper_420_restart").reconstruction
		let appMarkers = camera.markerOrder.filter { (0xE0...0xEF).contains($0) }
		#expect(appMarkers.count > 1)
		#expect(camera.appData.map(\.first) == appMarkers)
		for app in camera.appData {
			#expect(app.count == 1 + (Int(app[1]) << 8 | Int(app[2])))
		}
	}

	@Test(
		"DQT definitions keep file order, precision, slot, values and segment end",
		.disabled("pending implementation"))
	func quantDefinitionsKeepWireFacts() throws {}

	@Test(
		"each component names the definition active when its scan began",
		.disabled("pending implementation"))
	func componentsNameActiveDefinition() throws {}

	@Test(
		"DHT codes keep wire order, slot byte, counts, values and segment end, empty DHT included",
		.disabled("pending implementation"))
	func huffmanCodesKeepWireFacts() throws {}

	@Test(
		"scans keep component positions, table selectors and Ss, Se, Ah, Al",
		.disabled("pending implementation"))
	func scansKeepHeaderFacts() throws {}

	@Test(
		"blocks ending in ZRL symbols record their count at their coding position",
		.disabled("pending implementation"))
	func extraZeroRunsCountTrailingZRLs() throws {}

	@Test(
		"sequential scans refuse EOB runs, AC categories of 12 bits and DC outside Int16",
		.disabled("pending implementation"))
	func sequentialScansRefuseUnreconstructableSymbols() throws {}

	@Test(
		"pad bits accumulate across restarts and scans in coding order",
		.disabled("pending implementation"))
	func paddingBitsAccumulateAcrossRestartsAndScans() throws {}
}

/// APP typing follows libjxl `DetectIccProfile` and `DetectBlobs`.
@Suite("JPEG reconstruction APP typing")
struct JPEGReconstructionTypingTests {
	@Test(
		"canonical ICC_PROFILE chunks are typed ICC", .disabled("pending implementation"))
	func canonicalICCChunksAreTyped() throws {}

	@Test(
		"ICC chunks not numbered 1...n under one count throw",
		.disabled("pending implementation"))
	func irregularICCChunksThrow() throws {}

	@Test(
		"only the first Exif and first XMP APP1 are typed; a bare Exif tag stays untyped, a bare XMP tag is typed with an empty blob",
		.disabled("pending implementation"))
	func firstExifAndXMPAreTyped() throws {}
}

@Suite("JPEGData fields")
struct JPEGDataFieldsTests {
	@Test(
		"each unexpressible input throws its error", .disabled("pending implementation"))
	func unexpressibleInputThrows() throws {}

	@Test(
		"a component's quant_idx is the position of its bound definition",
		.disabled("pending implementation"))
	func quantIndexIsBoundDefinitionPosition() throws {}
}

@Suite("JPEG reconstruction")
struct JPEGReconstructionAssemblyTests {
	@Test(
		"Brotli input is untyped APP, then COM, inter-marker and tail bytes",
		.disabled("pending implementation"))
	func brotliInputOrder() throws {}

	@Test(
		"Exif and XMP blobs are the typed payloads after their tags",
		.disabled("pending implementation"))
	func metadataBlobsFollowTags() throws {}

	@Test(
		"an ICC-typed APP2 with no coded profile throws",
		.disabled("pending implementation"))
	func typedICCNeedsCodedProfile() throws {}
}

#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	/// The jbrd tail is a Brotli stream a reference decoder inflates to exactly
	/// the bytes `brotliInput` names.
	@Suite("JPEG reconstruction Brotli tail")
	struct JPEGReconstructionBrotliTests {
		@Test(
			"the stream after the fields inflates to the untyped bytes",
			.disabled("pending implementation"))
		func tailInflatesToBrotliInput() throws {}
	}
#endif
