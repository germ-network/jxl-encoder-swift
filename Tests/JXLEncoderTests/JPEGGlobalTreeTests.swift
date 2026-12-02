import Foundation
import Testing

@testable import JXLEncoder

@Suite("JPEG global modular tree")
struct JPEGGlobalTreeTests {
	private static func prepareFixture(
		_ name: String
	) throws -> (
		fixture: EntropyReferenceFixture,
		transcode: JPEGTranscode,
		dim: ImageDim,
		dcData: [DCGroupData],
		tables: [[UInt16]],
		prepared: ContextTree.Prepared
	) {
		let fixture = try EntropyReferenceFixture.load(name)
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
		var dcData: [DCGroupData] = (0..<dim.dcGroupCount).map { i in
			let rect = dim.pixelRect(
				ix: i % dim.widthInDCGroups, iy: i / dim.widthInDCGroups,
				dim: Geometry.dcGroupDim)
			let groupDim = ImageDim(
				width: rect.width, height: rect.height,
				blockAlignment: alignment)
			var data = DCGroupData(
				widthInBlocks: groupDim.widthInBlocks,
				heightInBlocks: groupDim.heightInBlocks,
				subsampling: transcode.subsampling, epfSharpness: 0)
			transcode.populateColorCorrelation(
				data: &data, blockX0: rect.x0 / Geometry.blockDim,
				blockY0: rect.y0 / Geometry.blockDim)
			return data
		}
		for by in 0..<dim.heightInBlocks {
			for bx in 0..<dim.widthInBlocks {
				for channel in 0..<3
				where transcode.subsampling.codesBlock(
					channel: channel, blockX: bx, blockY: by)
				{
					if transcode.isGrayscale && channel != 1 { continue }
					let sx = transcode.subsampling.subsampledX(
						channel: channel, blockX: bx)
					let sy = transcode.subsampling.subsampledY(
						channel: channel, blockY: by)
					let component = transcode.component(channel)
					guard sx < component.blocksPerLine,
						sy < component.blocksPerColumn
					else { continue }
					let groupX = bx / (Geometry.dcGroupDim / Geometry.blockDim)
					let groupY = by / (Geometry.dcGroupDim / Geometry.blockDim)
					let index = groupY * dim.widthInDCGroups + groupX
					let localX = transcode.subsampling.subsampledX(
						channel: channel,
						blockX: bx - groupX
							* (Geometry.dcGroupDim / Geometry.blockDim))
					let localY = transcode.subsampling.subsampledY(
						channel: channel,
						blockY: by - groupY
							* (Geometry.dcGroupDim / Geometry.blockDim))
					guard localX < dcData[index].planeWidths[channel],
						localY < dcData[index].planeHeights[channel]
					else { continue }
					dcData[index].quantDC[channel][
						localY * dcData[index].planeWidths[channel] + localX
					] = Int32(
						clamping: transcode.dc(
							channel: channel, x: sx, y: sy))
				}
			}
		}
		let tables = (0..<3).map { transcode.quantTable(channel: $0) }
		let quantTable = ContextTree.QuantTableChunk(tables: tables, dim: dim)
		let prepared = ContextTree.prepare(groups: dcData, quantTable: quantTable)
		return (fixture, transcode, dim, dcData, tables, prepared)
	}

	@Test("JPEG global tree and global histogram count match libjxl")
	func globalTreeMatchesReference() throws {
		for name in TreeLearnerTests.fixtureNames {
			let (fixture, _, _, dcData, tables, prepared) = try Self.prepareFixture(
				name)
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
			#expect(prepared.nodes == expectedNodes, Comment(rawValue: name))

			let expectedHistogramCount = Int(
				try fixture.integers(
					fixture.expected, "entropy.tree_jpeg.histogram_count")[0])
			let streams = try dcData.enumerated().map {
				try DCGroupEncoder.tokenStreams(
					data: $0.element, groupIndex: $0.offset, tree: prepared)
			}
			let qtTokens = QuantMatrixWriter.tokens(tables: tables, tree: prepared)
			let payloadTokens = streams.flatMap { $0.dc + $0.metadata } + qtTokens
			let dcCode = SectionOptimizer.modularCode(
				tokenStreams: [payloadTokens], contextCount: prepared.contextCount,
				extraDCPrecision: 0)
			#expect(
				dcCode.prefixCodes.count == expectedHistogramCount,
				Comment(rawValue: name))
		}
	}

	@Test("quant-table stream tokens match libjxl")
	func quantTableTokensMatchReference() throws {
		for name in TreeLearnerTests.fixtureNames {
			let (fixture, _, _, _, tables, prepared) = try Self.prepareFixture(name)
			let expectedTokens = try fixture.integers(
				fixture.expected, "entropy.tree_jpeg.quant_table_tokens")
			let actual = QuantMatrixWriter.tokens(tables: tables, tree: prepared)
			let actualPairs = actual.flatMap { [Int64($0.context), Int64($0.value)] }
			#expect(actualPairs == expectedTokens, Comment(rawValue: name))
		}
	}
}
