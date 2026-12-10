import Testing

@testable import JXLEncoder

@Suite("prefix code construction: Huffman depth limit and empty histograms")
struct PrefixCodeConstructionTests {
	/// libjxl's CreateHuffmanTree retries with a raised count floor until every
	/// depth fits the limit (enc_huffman_tree.cc:126-130). Each histogram of
	/// the fixture builds a deeper tree on its first pass, and the depths
	/// libjxl settles on come from the retry.
	private func expectDepthsMatchLibjxl(fixture name: String, limit: Int) throws {
		let fixture = try EntropyReferenceFixture.load(name)
		let fixtureLimit = try fixture.integers(fixture.input, "input.huffman.tree_limit")
		#expect(fixtureLimit == [Int64(limit)])
		let lengths = try fixture.integers(fixture.input, "input.huffman.lengths")
		let counts = try fixture.integers(fixture.input, "input.huffman.counts")
		let expectedDepths = try fixture.integers(
			fixture.expected, "entropy.huffman.depths")
		var offset = 0
		for length in lengths {
			let end = offset + Int(length)
			let histogram = counts[offset..<end].map(UInt32.init)
			// `createTree` compares depths against `UInt8(treeLimit)`, so this
			// limit is high enough that the first pass is final.
			let firstPass = HuffmanTree.createTree(
				counts: histogram, length: histogram.count,
				treeLimit: Int(UInt8.max))
			#expect(Int(firstPass.max() ?? 0) > limit)
			let actual = HuffmanTree.createTree(
				counts: histogram, length: histogram.count, treeLimit: limit)
			#expect(actual.map(Int64.init) == Array(expectedDepths[offset..<end]))
			offset = end
		}
		#expect(offset == expectedDepths.count)
	}

	@Test("depths match libjxl when the first tree exceeds limit 15")
	func depthsMatchLibjxlPastLimit15() throws {
		try expectDepthsMatchLibjxl(fixture: "huffman_tree_past_limit_15", limit: 15)
	}

	/// Same retry at the tighter limit libjxl uses for small codes.
	@Test("depths match libjxl when the first tree exceeds limit 5")
	func depthsMatchLibjxlPastLimit5() throws {
		try expectDepthsMatchLibjxl(fixture: "huffman_tree_past_limit_5", limit: 5)
	}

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
