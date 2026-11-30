#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation
	import Testing

	@testable import JXLEncoder

	/// The jbrd fields against pinned libjxl `EncodeJPEGData` through the
	/// `jpeg-jbrd-fields` harness command at `JXL_HARNESS_PATH`.
	@Suite("JPEG reconstruction native integration")
	struct JPEGReconstructionNativeTests {
		@Test(
			"fields equal libjxl's for every portable JPEG fixture both sides express",
			.disabled("pending implementation"))
		func fieldsMatchLibjxl() throws {}

		@Test(
			"libjxl refuses exactly the fixtures whose T.81 binding leaves a differing definition unused",
			.disabled("pending implementation"))
		func libjxlRefusalsAreActiveBindingDivergences() throws {}
	}
#endif
