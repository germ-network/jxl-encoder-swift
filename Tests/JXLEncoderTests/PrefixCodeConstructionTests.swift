import Testing

@testable import JXLEncoder

@Suite("prefix code construction: Huffman depth limit and empty histograms")
struct PrefixCodeConstructionTests {
	/// libjxl's CreateHuffmanTree retries with a raised count floor until every
	/// depth fits the limit (enc_huffman_tree.cc:126-130); the first attempt on
	/// this fixture exceeds 15.
	@Test(
		"depths match libjxl when the first tree exceeds limit 15",
		.disabled("pending implementation"))
	func depthsMatchLibjxlPastLimit15() throws {}

	/// Same retry at the tighter limit libjxl uses for small codes.
	@Test(
		"depths match libjxl when the first tree exceeds limit 5",
		.disabled("pending implementation"))
	func depthsMatchLibjxlPastLimit5() throws {}

	/// An all-zero histogram builds an empty code instead of trapping, as
	/// libjxl returns early for an alphabet of at most one symbol
	/// (enc_ans.cc:640).
	@Test(
		"an all-zero histogram builds a code that serializes, without trapping",
		.disabled("pending implementation"))
	func allZeroHistogramBuildsCode() throws {}
}
