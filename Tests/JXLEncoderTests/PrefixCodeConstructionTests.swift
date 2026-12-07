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

	/// An all-zero histogram builds an all-zero code instead of trapping, as
	/// libjxl returns early for an alphabet of at most one symbol
	/// (enc_ans.cc:640).
	@Test("an all-zero histogram builds a code that serializes, without trapping")
	func allZeroHistogramBuildsCode() throws {
		for width in [0, 8] {
			let histogram = Histogram(counts: [UInt32](repeating: 0, count: width))
			let code = try #require(
				HistogramCluster.buildPrefixCodes([histogram]).first)
			#expect(code.depths == [UInt8](repeating: 0, count: width))
			#expect(code.bits == [UInt16](repeating: 0, count: width))

			var actual = BitWriter()
			PrefixCodeWriter.writePrefixCodes([code], writer: &actual)
			// libjxl writes the uint configs, then varlen(max(1, size) - 1), and no
			// code body (enc_ans.cc:974-986).
			var expected = BitWriter()
			PrefixCodeWriter.writeUintConfigs(
				count: 1, logAlphaSize: PrefixCodeWriter.prefixMaxBits,
				writer: &expected)
			PrefixCodeWriter.storeVarLenUInt16(0, writer: &expected)
			#expect(actual.bitsWritten == expected.bitsWritten)
			#expect(actual.bytes == expected.bytes)
		}
	}
}
