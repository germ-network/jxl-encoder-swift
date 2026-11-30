import Testing

@testable import JXLEncoder

/// Counts what a DC group section actually emits.
///
/// The subsampled transcode desynchronises somewhere inside this section,
/// between the DC image and the AC metadata that follows it. Counting the
/// tokens of both streams lets them be compared against what the decoder
/// allocates rather than inferred from the failure.
@Suite("DC group token counts")
struct DCGroupTokenCountTests {
	static func tokenCount(_ data: DCGroupData) throws -> Int {
		let tree = ContextTree.prepare(groups: [data], jpegTranscode: false)
		let streams = try DCGroupEncoder.tokenStreams(
			data: data, groupIndex: 0, tree: tree)
		return streams.dc.count + streams.metadata.count
	}

	/// Tokens the DC image contributes: one per sample of each channel's plane.
	static func expectedDC(_ data: DCGroupData) -> Int {
		(0..<3).reduce(0) { $0 + data.planeWidths[$1] * data.planeHeights[$1] }
	}

	/// Tokens the AC metadata contributes. None of these are subsampled: the
	/// colour-correlation maps sit on the 8-block colour-tile grid, and the
	/// strategy, quant field and sharpness are one per full-resolution block.
	static func expectedACMetadata(_ data: DCGroupData) -> Int {
		let blocks = data.widthInBlocks * data.heightInBlocks
		return 2 * data.cmapWidth * data.cmapHeight + 3 * blocks
	}

	/// 4:4:4 is the case that works, so it fixes the accounting.
	@Test("4:4:4 emits one DC token per block per channel")
	func fourFourFour() throws {
		let data = DCGroupData(widthInBlocks: 13, heightInBlocks: 9)
		#expect(Self.expectedDC(data) == 3 * 13 * 9)
		#expect(
			try Self.tokenCount(data) == Self.expectedDC(data)
				+ Self.expectedACMetadata(data))
	}

	/// The subsampled case. The decoder allocates `13 >> 1` by `9 >> 1` for each
	/// chroma plane, so the DC image should be 117 + 24 + 24 = 165 tokens.
	@Test("4:2:0 emits the count the decoder allocates for")
	func fourTwoZero() throws {
		let subsampling = ChromaSubsampling.fromJPEG(
			horizontalSampling: [2, 1, 1], verticalSampling: [2, 1, 1])!
		let data = DCGroupData(
			widthInBlocks: 13, heightInBlocks: 9, subsampling: subsampling)

		#expect(data.planeWidths == [6, 13, 6])
		#expect(data.planeHeights == [4, 9, 4])
		#expect(Self.expectedDC(data) == 117 + 24 + 24)
		#expect(
			try Self.tokenCount(data) == Self.expectedDC(data)
				+ Self.expectedACMetadata(data))
	}

	/// Subsampling must not disturb the AC metadata, which is what follows the DC
	/// image in the same section — if it did, the two would be indistinguishable
	/// as causes of the desync.
	@Test("subsampling changes only the DC image, not the metadata after it")
	func metadataUnaffected() throws {
		let plain = DCGroupData(widthInBlocks: 13, heightInBlocks: 9)
		let subsampled = DCGroupData(
			widthInBlocks: 13, heightInBlocks: 9,
			subsampling: ChromaSubsampling.fromJPEG(
				horizontalSampling: [2, 1, 1], verticalSampling: [2, 1, 1])!)

		#expect(Self.expectedACMetadata(plain) == Self.expectedACMetadata(subsampled))
		let plainCount = try Self.tokenCount(plain)
		let subsampledCount = try Self.tokenCount(subsampled)
		#expect(
			plainCount - subsampledCount
				== Self.expectedDC(plain) - Self.expectedDC(subsampled))
	}
}
