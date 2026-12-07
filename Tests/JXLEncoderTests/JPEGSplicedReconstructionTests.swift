#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation
	import Testing

	@testable import JXLEncoder

	/// djxl rebuilds spliced inputs that libjxl at the pin also recompresses
	/// and rebuilds byte for byte. The binary comes only from `DJXL_REFERENCE`.
	@Suite("JPEG spliced-input reconstruction by djxl")
	struct JPEGSplicedReconstructionTests {
		@Test(
			"djxl rebuilds a bare XMP before XMP, and unlisted marker bytes, byte for byte",
			.enabled(if: ExternalDecoder.binary(variable: "DJXL_REFERENCE") != nil))
		func reconstructsSplicedInputs() throws {
			let binary = try #require(
				ExternalDecoder.binary(variable: "DJXL_REFERENCE"))
			let sources = [
				try JXLContainerTests.jpeg(withAPP1: [
					JXLContainerTests.xmpTag,
					JXLContainerTests.xmpTag + JXLContainerTests.xmpPayload,
				]),
				try JPEGParserTests.withUnlistedMarkers(
					JPEGParserTests.fixture("small_444")),
			]
			for source in sources {
				let container = try #require(Encoder.recompressJPEG(source))
				#expect(
					try DJXLReconstructionTests.reconstruct(
						container, binary: binary)
						== source)
			}
		}
	}
#endif
