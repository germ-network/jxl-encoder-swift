import Testing

@testable import JXLEncoder

@Suite("e4 tree learner")
struct TreeLearnerTests {
	@Test(
		"tree fixtures cover splits on properties 0, 9 and 15, a leaf-only result and both property sets",
		.disabled("not yet implemented"))
	func fixturesCoverEveryLearnedProperty() throws {}

	@Test(
		"learned quant-table subtree matches libjxl for each tree fixture",
		.disabled("not yet implemented"))
	func learnedTreeMatchesReference() throws {}
}
