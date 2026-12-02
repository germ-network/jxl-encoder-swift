import Testing

@testable import JXLEncoder

@Suite("e4 tree learner")
struct TreeLearnerTests {
	static let fixtureNames: [String] = [
		"tree_jpeg_distinct_quant",
		"tree_jpeg_flower_513x267",
		"tree_jpeg_flower_1024",
		"tree_jpeg_prop0_512x256",
		"tree_jpeg_prop9_512x256",
		"tree_jpeg_prop9_1024x512",
		"tree_jpeg_prop9_768x768",
		"tree_jpeg_prop15_512x256",
		"tree_jpeg_prop15_768x768",
		"tree_jpeg_ndc2_2304x256",
	]

	/// Extracts the split property sequence from the quant-table subtree (>3n) of a dumped global tree.
	static func qtSubtreeProperties(nodes: [Int64], dcGroupCount: Int64) throws -> [Int64] {
		func nodeAt(_ index: Int) -> ArraySlice<Int64> {
			let base = index * 7
			return nodes[base..<(base + 7)]
		}
		// Root is Split(1, 2n); its > child (lchild) is Split(1, 3n); its > child is the QT subtree.
		let root = nodeAt(0)
		try #require(root[root.startIndex] == 1)
		try #require(root[root.startIndex + 1] == 2 * dcGroupCount)
		let acAndQT = nodeAt(Int(root[root.startIndex + 2]))
		try #require(acAndQT[acAndQT.startIndex] == 1)
		try #require(acAndQT[acAndQT.startIndex + 1] == 3 * dcGroupCount)
		let qtRootIndex = Int(acAndQT[acAndQT.startIndex + 2])

		var stack = [qtRootIndex]
		var properties: [Int64] = []
		while let index = stack.popLast() {
			let node = nodeAt(index)
			let property = node[node.startIndex]
			if property == -1 { continue }
			properties.append(property)
			stack.append(Int(node[node.startIndex + 2]))
			stack.append(Int(node[node.startIndex + 3]))
		}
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

	@Test(
		"learned quant-table subtree matches libjxl for each tree fixture",
		.disabled("not yet implemented"))
	func learnedTreeMatchesReference() throws {}
}
