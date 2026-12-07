import Testing

@testable import JXLEncoder

/// Internal geometry that disagrees is a programmer error: like libjxl's
/// JXL_ENSURE and U32 selector failure, the encoder stops rather than skip
/// samples or TOC entries.
@Suite("Encoder internal guards")
struct EncoderGuardTests {
	@Test("TOC entries cover every band edge", .disabled("pending"))
	func tocEntryCoversEveryBandEdge() {}

	#if compiler(>=6.2) && (os(macOS) || os(Linux))
		@Test("a section beyond the largest TOC band traps", .disabled("pending"))
		func tocEntryTrapsBeyondLargestBand() async {}

		@Test("an oversized XYB stripe traps", .disabled("pending"))
		func computeACGroupTrapsOnOversizedStripe() async {}

		@Test("an AC group overrunning its DC group traps", .disabled("pending"))
		func assembleTrapsOnOutOfRangeGroup() async {}

		@Test("a JPEG group DC copy overrunning its DC group traps", .disabled("pending"))
		func copyGroupDCTrapsOnOverrun() async {}
	#endif
}
