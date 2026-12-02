import Testing

@testable import JXLEncoder

@Suite("JPEG global modular tree")
struct JPEGGlobalTreeTests {
	@Test(
		"JPEG global tree and global histogram count match libjxl",
		.disabled("not yet implemented"))
	func globalTreeMatchesReference() throws {}

	@Test(
		"quant-table stream tokens match libjxl",
		.disabled("not yet implemented"))
	func quantTableTokensMatchReference() throws {}
}
