import Testing

@testable import JXLEncoder

/// Every token path encodes with the code's selected hybrid-uint
/// configurations, falling back to (4, 2, 0) only when none were selected.
@Suite("token writers honour the code's uint configurations")
struct UintConfigurationRoutingTests {
	@Test(
		"a staged prefix section encodes with a non-default uint configuration",
		.disabled("pending implementation"))
	func prefixSectionUsesSelectedConfiguration() throws {}

	@Test(
		"a staged ANS section encodes with a non-default uint configuration",
		.disabled("pending implementation"))
	func ansSectionUsesSelectedConfiguration() throws {}

	@Test(
		"a single token written through BitWriter uses the selected configuration",
		.disabled("pending implementation"))
	func bitWriterTokenUsesSelectedConfiguration() throws {}
}
