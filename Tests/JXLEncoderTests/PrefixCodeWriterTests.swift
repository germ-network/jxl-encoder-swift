import Foundation
import Testing

@testable import JXLEncoder

/// Adaptive tree depths come from the pinned full-libjxl primitive fixture.
@Suite("Prefix code writer")
struct PrefixCodeWriterTests {
	@Test("CreateHuffmanTree matches pinned full libjxl")
	func huffmanTree() throws {
		let fixture = try EntropyReferenceFixture.load("huffman_tree_full_reference")
		let limit = try fixture.integers(fixture.input, "input.huffman.tree_limit")
		let lengths = try fixture.integers(fixture.input, "input.huffman.lengths")
		let counts = try fixture.integers(fixture.input, "input.huffman.counts")
		let expectedLengths = try fixture.integers(
			fixture.expected, "entropy.huffman.lengths")
		let expectedDepths = try fixture.integers(
			fixture.expected, "entropy.huffman.depths")
		#expect(limit == [15] && lengths == expectedLengths)
		#expect(lengths.reduce(0, +) == Int64(counts.count))
		var offset = 0
		for length in lengths {
			let end = offset + Int(length)
			let histogram = counts[offset..<end].map(UInt32.init)
			let actual = HuffmanTree.createTree(
				counts: histogram, length: histogram.count,
				treeLimit: Int(limit[0]))
			#expect(actual.map(Int64.init) == Array(expectedDepths[offset..<end]))
			offset = end
		}
		#expect(offset == expectedDepths.count)
	}

	/// Canonical codes must be prefix-free and use their stated lengths, or the
	/// decoder desynchronises.
	@Test("generated symbols form a valid canonical code")
	func canonicalCodes() {
		let counts: [UInt32] = [10, 3, 3, 2, 1, 1, 1]
		let depths = HuffmanTree.createTree(
			counts: counts, length: counts.count, treeLimit: 15)
		let bits = HuffmanTree.convertBitDepthsToSymbols(
			depth: depths, length: counts.count)
		// Kraft equality: a complete code sums to exactly 1.
		var kraft = 0.0
		for d in depths where d != 0 { kraft += pow(2.0, -Double(d)) }
		#expect(abs(kraft - 1.0) < 1e-9)
		for i in 0..<counts.count where depths[i] != 0 {
			#expect(bits[i] < (1 << UInt16(depths[i])))
		}
	}
}
