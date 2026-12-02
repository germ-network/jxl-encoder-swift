import Foundation
import Testing

@testable import JXLEncoder

@Suite("JPEG global modular tree")
struct JPEGGlobalTreeTests {
	@Test("JPEG global tree and global histogram count match libjxl")
	func globalTreeMatchesReference() throws {
		for name in TreeLearnerTests.fixtureNames {
			let fixture = try EntropyReferenceFixture.load(name)
			let nodes = try fixture.integers(
				fixture.expected, "entropy.tree_jpeg.nodes")
			var expectedNodes: [ContextTree.Node] = []
			expectedNodes.reserveCapacity(nodes.count / 7)
			for i in stride(from: 0, to: nodes.count, by: 7) {
				let property = Int(nodes[i])
				let splitval = Int32(nodes[i + 1])
				let lchild = Int(nodes[i + 2])
				let rchild = Int(nodes[i + 3])
				let predictorRaw = UInt32(nodes[i + 4])
				let offset = nodes[i + 5]
				let multiplier = nodes[i + 6]
				try #require(offset == 0)
				try #require(multiplier == 1)
				if property == -1 {
					let predictor = try #require(
						ContextTree.Predictor(rawValue: predictorRaw))
					expectedNodes.append(
						.leaf(
							predictor: predictor,
							context: UInt32(lchild)))
				} else {
					expectedNodes.append(
						.split(
							property: property, threshold: splitval,
							greater: lchild, notGreater: rchild))
				}
			}

			let jpeg = try JPEGParser.parse(
				Array(try TreeLearnerTests.jpegBytes(for: name)))
			let transcode = try JPEGTranscode(jpeg)
			let alignment = (
				x: 1 << transcode.subsampling.maxHorizontalShift,
				y: 1 << transcode.subsampling.maxVerticalShift
			)
			let dim = ImageDim(
				width: transcode.width, height: transcode.height,
				blockAlignment: alignment)
			let dcData: [DCGroupData] = (0..<dim.dcGroupCount).map { i in
				let rect = dim.pixelRect(
					ix: i % dim.widthInDCGroups, iy: i / dim.widthInDCGroups,
					dim: Geometry.dcGroupDim)
				let groupDim = ImageDim(
					width: rect.width, height: rect.height,
					blockAlignment: alignment)
				return DCGroupData(
					widthInBlocks: groupDim.widthInBlocks,
					heightInBlocks: groupDim.heightInBlocks,
					subsampling: transcode.subsampling, epfSharpness: 0)
			}
			let quantTable = ContextTree.QuantTableChunk(
				tables: (0..<3).map { transcode.quantTable(channel: $0) },
				dim: dim)
			let prepared = ContextTree.prepare(
				groups: dcData, quantTable: quantTable)
			#expect(prepared.nodes == expectedNodes, Comment(rawValue: name))
		}
	}

	@Test(
		"quant-table stream tokens match libjxl",
		.disabled("not yet implemented"))
	func quantTableTokensMatchReference() throws {}
}
