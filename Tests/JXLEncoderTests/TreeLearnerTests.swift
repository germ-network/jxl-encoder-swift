import Foundation
import Testing

@testable import JXLEncoder

@Suite("e4 tree learner")
struct TreeLearnerTests {
	static let fixtureNames: [String] = [
		"tree_jpeg_distinct_quant",
		"tree_jpeg_flower_513x267",
		"tree_jpeg_flower_1024",
		"tree_jpeg_prop0_512x256",
		"tree_jpeg_prop0_depth2_512x256",
		"tree_jpeg_prop9_512x256",
		"tree_jpeg_prop9_1024x512",
		"tree_jpeg_prop9_768x768",
		"tree_jpeg_prop15_512x256",
		"tree_jpeg_prop15_768x768",
		"tree_jpeg_ndc2_2304x256",
		"tree_jpeg_neartie_512x256",
	]

	static func jpegBytes(for fixtureName: String) throws -> Data {
		let bundle = Bundle.module
		let url: URL? =
			switch fixtureName {
			case "tree_jpeg_distinct_quant":
				bundle.url(
					forResource: "distinct_quant_tables", withExtension: "jpg",
					subdirectory: "Fixtures/semantic")
			case "tree_jpeg_flower_513x267":
				bundle.url(
					forResource: "jpeg_flower_513x267_420",
					withExtension: "jpg",
					subdirectory: "Fixtures/semantic")
			default:
				bundle.url(
					forResource: fixtureName, withExtension: "jpg",
					subdirectory: "Fixtures/entropy")
			}
		let resolved = try #require(url)
		return try Data(contentsOf: resolved)
	}

	static func qtSubtreeDraft(nodes: [Int64], dcGroupCount: Int64) throws -> ContextTree.Draft
	{
		func nodeAt(_ index: Int) -> ArraySlice<Int64> {
			let base = index * 7
			return nodes[base..<(base + 7)]
		}
		func build(_ index: Int) throws -> ContextTree.Draft {
			let node = nodeAt(index)
			let property = Int(node[node.startIndex])
			let splitval = Int32(node[node.startIndex + 1])
			let greater = Int(node[node.startIndex + 2])
			let notGreater = Int(node[node.startIndex + 3])
			let predictorRaw = UInt32(node[node.startIndex + 4])
			let offset = node[node.startIndex + 5]
			let multiplier = node[node.startIndex + 6]
			try #require(offset == 0)
			try #require(multiplier == 1)
			if property == -1 {
				let predictor = try #require(
					ContextTree.Predictor(rawValue: predictorRaw))
				return .leaf(predictor)
			}
			return .split(
				property: property, threshold: splitval,
				greater: try build(greater), notGreater: try build(notGreater))
		}
		let root = nodeAt(0)
		try #require(root[root.startIndex] == 1)
		try #require(root[root.startIndex + 1] == 2 * dcGroupCount)
		let acAndQT = nodeAt(Int(root[root.startIndex + 2]))
		try #require(acAndQT[acAndQT.startIndex] == 1)
		try #require(acAndQT[acAndQT.startIndex + 1] == 3 * dcGroupCount)
		return try build(Int(acAndQT[acAndQT.startIndex + 2]))
	}

	/// Extracts the split property sequence from the quant-table subtree (>3n) of a dumped global tree.
	static func qtSubtreeProperties(nodes: [Int64], dcGroupCount: Int64) throws -> [Int64] {
		func collect(_ draft: ContextTree.Draft, into properties: inout [Int64]) {
			switch draft {
			case .leaf:
				return
			case .split(let property, _, let greater, let notGreater):
				properties.append(Int64(property))
				collect(greater, into: &properties)
				collect(notGreater, into: &properties)
			}
		}
		var properties: [Int64] = []
		collect(
			try qtSubtreeDraft(nodes: nodes, dcGroupCount: dcGroupCount),
			into: &properties)
		return properties
	}

	@Test(
		"tree fixtures cover splits on properties 0, 9 and 15, a leaf-only result and both property sets"
	)
	func fixturesCoverEveryLearnedProperty() throws {
		var splitProperties = Set<Int64>()
		var sawLeafOnlyQT = false
		var sawBelow30Streams = false
		var sawAtLeast30Streams = false
		var sawSplitAtLeast30Streams = false
		var sawTwoDCGroups = false

		for name in Self.fixtureNames {
			let fixture = try EntropyReferenceFixture.load(name)
			let streams = try fixture.integers(
				fixture.input, "input.tree_jpeg.stream_count")[0]
			let dcGroups = try fixture.integers(
				fixture.input, "input.tree_jpeg.dc_group_count")[0]
			let nodes = try fixture.integers(
				fixture.expected, "entropy.tree_jpeg.nodes")

			let properties = try Self.qtSubtreeProperties(
				nodes: nodes, dcGroupCount: dcGroups)
			if streams < 30 {
				sawBelow30Streams = true
			} else {
				sawAtLeast30Streams = true
				if !properties.isEmpty { sawSplitAtLeast30Streams = true }
			}
			if dcGroups == 2 { sawTwoDCGroups = true }

			if properties.isEmpty {
				sawLeafOnlyQT = true
			} else {
				splitProperties.formUnion(properties)
			}
		}

		#expect(splitProperties.contains(0))
		#expect(splitProperties.contains(9))
		#expect(splitProperties.contains(15))
		#expect(sawLeafOnlyQT)
		#expect(sawBelow30Streams)
		#expect(sawAtLeast30Streams)
		#expect(sawSplitAtLeast30Streams)
		#expect(sawTwoDCGroups)
	}

	/// At the quant-table root the best split's cost plus the split threshold
	/// equals the unsplit estimate exactly when the four lanes are summed
	/// (l0 + l1) + (l2 + l3), so libjxl keeps a leaf. Another reduction order
	/// breaks the tie and the learner splits.
	@Test("near-tie fixture learns libjxl's tree under its NEON reduction order")
	func nearTieFixtureMatchesLibjxl() throws {
		let name = "tree_jpeg_neartie_512x256"
		#expect(try Self.expectedQTSubtree(name) == .leaf(.gradient))
		#expect(try Self.learnedQTSubtree(name) == Self.expectedQTSubtree(name))
	}

	static func expectedQTSubtree(_ name: String) throws -> ContextTree.Draft {
		let fixture = try EntropyReferenceFixture.load(name)
		return try qtSubtreeDraft(
			nodes: try fixture.integers(fixture.expected, "entropy.tree_jpeg.nodes"),
			dcGroupCount: try fixture.integers(
				fixture.input, "input.tree_jpeg.dc_group_count")[0])
	}

	static func learnedQTSubtree(_ name: String) throws -> ContextTree.Draft {
		let fixture = try EntropyReferenceFixture.load(name)
		let streamCount = Int(
			try fixture.integers(fixture.input, "input.tree_jpeg.stream_count")[0])
		let dcGroups = try fixture.integers(
			fixture.input, "input.tree_jpeg.dc_group_count")[0]
		let jpeg = try JPEGParser.parse(Array(try jpegBytes(for: name)))
		let transcode = try JPEGTranscode(jpeg)
		let channels = (0..<3).map {
			transcode.quantTable(channel: $0).map(Int32.init)
		}
		return TreeLearner.learn(
			image: TreeLearner.Image(width: 8, height: 8, channels: channels),
			streamID: 1 + 3 * Int(dcGroups),
			properties: TreeLearner.properties(streamCount: streamCount))
	}

	@Test("learned quant-table subtree matches libjxl for each tree fixture")
	func learnedTreeMatchesReference() throws {
		for name in Self.fixtureNames {
			#expect(
				try Self.learnedQTSubtree(name) == Self.expectedQTSubtree(name),
				Comment(rawValue: name))
		}
	}
}
