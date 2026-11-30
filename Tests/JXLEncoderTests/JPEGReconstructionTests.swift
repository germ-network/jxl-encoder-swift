import Foundation
import Testing

@testable import JXLEncoder

/// The parser keeps every fact libjxl `JPEGData` records, each pinned on a
/// fixture or a byte-level edit that exercises it.
@Suite("JPEG reconstruction retention")
struct JPEGReconstructionRetentionTests {
	@Test(
		"marker order lists every marker after SOI, with 0xFF for skipped bytes",
		.disabled("pending implementation"))
	func markerOrderListsEveryMarker() throws {}

	@Test(
		"inter-marker data keeps each skipped run, fill bytes included",
		.disabled("pending implementation"))
	func interMarkerDataKeepsSkippedRuns() throws {}

	@Test("tail data keeps the bytes after EOI", .disabled("pending implementation"))
	func tailDataKeepsBytesAfterEOI() throws {}

	@Test(
		"APP and COM segments keep marker, length and payload in file order",
		.disabled("pending implementation"))
	func appAndCOMSegmentsKeepWireBytes() throws {}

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
