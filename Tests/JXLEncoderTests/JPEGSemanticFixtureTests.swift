import Foundation
import Testing

@testable import JXLEncoder

struct JPEGSemanticCorpusEntry: Sendable, CustomTestStringConvertible {
	let name: String
	let jpegFixture: String

	var testDescription: String { name }
	static let categories = [
		"image_header", "image_sample_format", "frame", "frame_flags",
		"gaborish", "epf", "x_matrix_scale", "b_matrix_scale", "coeff_order",
		"block_context", "context_map", "quant_field", "ac_entropy",
		"ac_entropy_alphabet",
	]
	var applicableCategories: [String] {
		name == "ac_entropy_jpeg_2x1"
			? ["ac_entropy", "ac_entropy_alphabet"] : Self.categories
	}
	static let all: [Self] = [
		("jpeg_small_444", "small_444"), ("jpeg_small_422", "small_422"),
		("jpeg_small_440", "small_440"), ("jpeg_hopper_420_odd", "hopper_420_odd"),
		("jpeg_hopper_420_restart", "hopper_420_restart"),
		("jpeg_hopper_420_sof1", "hopper_420_sof1"),
		("jpeg_hopper_gray_odd", "hopper_gray_odd"),
		("ac_entropy_jpeg_2x1", "ac_entropy_jpeg_2x1"),
		("jpeg_flat_444", "jpeg_flat_444"),
		("jpeg_flower_513x267_420", "jpeg_flower_513x267_420"),
		("jpeg_flower_513x267_422", "ac_entropy_jpeg_2x1"),
		("jpeg_flower_513x267_440", "jpeg_flower_513x267_440"),
		(
			"jpeg_tiles_736x720_luma_subsampled",
			"jpeg_tiles_736x720_luma_subsampled"
		),
	].map { name, fixture in
		JPEGSemanticCorpusEntry(name: name, jpegFixture: fixture)
	}
	static let rejectedJPEGFixtures = ["small_411"]

	static func jpegBytes(_ jpegFixture: String) throws -> [UInt8] {
		let bytes: [UInt8]
		do {
			bytes = try JPEGParserTests.fixture(jpegFixture)
		} catch {
			guard
				let url = Bundle.module.url(
					forResource: jpegFixture, withExtension: "jpg",
					subdirectory: "Fixtures/semantic")
			else { throw error }
			bytes = [UInt8](try Data(contentsOf: url))
		}
		return bytes
	}

	func encoded() throws -> SwiftJPEGSemanticEncoding.Result {
		let bytes = try Self.jpegBytes(jpegFixture)
		return try SwiftJPEGSemanticEncoding.encode(
			JPEGTranscode(JPEGParser.parse(bytes)))
	}
}

struct JPEGSemanticCase: Sendable, CustomTestStringConvertible {
	let entry: JPEGSemanticCorpusEntry
	let category: String

	var testDescription: String { "\(entry.name)#\(category)" }
	static var all: [Self] {
		JPEGSemanticCorpusEntry.all.flatMap { entry in
			entry.applicableCategories.map {
				JPEGSemanticCase(entry: entry, category: $0)
			}
		}
	}
	static var references: Set<String> {
		Set(
			all.map {
				"Tests/JXLEncoderTests/Fixtures/semantic/\($0.entry.name).sem#\($0.category)"
			}
		)
		.union([
			"Tests/JXLEncoderTests/Fixtures/semantic/distinct_quant_tables.sem#block_context",
			"Tests/JXLEncoderTests/Fixtures/semantic/cfl_tile_65x8_source.sem#jpeg_cfl",
		])
	}
	static let contextWitnessCategory = "jpeg_context"
	static var contextWitnessReferences: Set<String> {
		Set(
			["420", "422", "440"].map {
				"Tests/JXLEncoderTests/Fixtures/semantic/jpeg_flower_513x267_\($0)_context.sem#\(contextWitnessCategory)"
			}
		)
		.union([
			"Tests/JXLEncoderTests/Fixtures/semantic/distinct_quant_tables_context.sem#jpeg_context",
			"Tests/JXLEncoderTests/Fixtures/semantic/jpeg_tiles_736x720_luma_subsampled_context.sem#jpeg_context",
		])
	}
	static func contextWitnessContains(_ category: String, fixture: String) -> Bool {
		guard category == contextWitnessCategory,
			let dump = try? SemanticDump(fixture: fixture)
		else { return false }
		return dump.fields.keys.contains {
			$0.split(separator: ".").first == Substring(category)
		}
	}
}

@Suite("JPEG semantic fixtures")
struct JPEGSemanticFixtureTests {
	@Test(
		"the recomposed JPEG encode is byte-identical to Encoder.encodeJPEG",
	)
	func jpegRecompositionMatchesEncoder() throws {
		for entry in JPEGSemanticCorpusEntry.all {
			let result = try entry.encoded()
			let transcode = try JPEGTranscode(
				JPEGParser.parse(
					JPEGSemanticCorpusEntry.jpegBytes(entry.jpegFixture)))
			let referenceEncoding = try Encoder.encodeJPEG(transcode)
			let matches = result.codestream.elementsEqual(referenceEncoding)
			#expect(matches)
		}
		let baseline = try #require(
			JPEGSemanticCorpusEntry.all.first { $0.name == "jpeg_small_444" })
		let decisions = try baseline.encoded().decisions
		var groups = decisions.acGroups
		var changedToken = false
		for group in groups.indices where !changedToken {
			guard let token = groups[group].first else { continue }
			groups[group][0] = Token(context: token.context, value: token.value + 1)
			changedToken = true
		}
		#expect(changedToken)
		let changed = SwiftJPEGFrameDecisions(
			transcode: decisions.transcode, coeffOrder: decisions.coeffOrder,
			blockContextMap: decisions.blockContextMap, dcCode: decisions.dcCode,
			acCode: decisions.acCode, loopFilter: decisions.loopFilter,
			acGroups: groups)
		let changedBytes = try SwiftJPEGSemanticEncoding.recompose(changed)
		let baselineBytes = try baseline.encoded().codestream
		let changedCodestream = !changedBytes.elementsEqual(baselineBytes)
		#expect(changedCodestream)
		let invalidCode = EntropyCode(
			contextMap: [], prefixCodes: decisions.acCode.prefixCodes,
			originalContextMap: decisions.acCode.originalContextMap,
			ansInfoTables: decisions.acCode.ansInfoTables,
			uintConfigurations: nil,
			logAlphabetSize: decisions.acCode.logAlphabetSize)
		let invalid = SwiftJPEGFrameDecisions(
			transcode: decisions.transcode, coeffOrder: decisions.coeffOrder,
			blockContextMap: decisions.blockContextMap, dcCode: decisions.dcCode,
			acCode: invalidCode, loopFilter: decisions.loopFilter,
			acGroups: decisions.acGroups)
		let invalidDumpRejected = (try? SemanticDump(swiftJPEGDecisions: invalid)) == nil
		#expect(invalidDumpRejected)
	}

	@Test(
		"actual Swift JPEG decisions match the pinned reference categories",
	)
	func jpegMatchesReference() throws {
		let encoded = try Dictionary(
			uniqueKeysWithValues: JPEGSemanticCorpusEntry.all.map {
				($0.name, try $0.encoded())
			})

		for semanticCase in JPEGSemanticCase.all {
			let actual = try SemanticDump(
				swiftJPEGDecisions: encoded[semanticCase.entry.name]!.decisions)
			let reference = try SemanticDump(fixture: semanticCase.entry.name)
			let actualCategory = actual.restricted(to: [semanticCase.category])
			let referenceCategory = reference.restricted(to: [semanticCase.category])
			#expect(
				!actualCategory.fields.isEmpty && !referenceCategory.fields.isEmpty,
				"\(semanticCase.testDescription): empty category")
			let differences = actualCategory.differences(from: referenceCategory)
			#expect(
				differences.isEmpty,
				"\(semanticCase.testDescription): \(differences)")
		}

	}

	@Test("the JPEG adapter preserves shared AC validation errors")
	func jpegAdapterPreservesACValidationErrors() throws {
		let entry = try #require(
			JPEGSemanticCorpusEntry.all.first { $0.name == "jpeg_small_444" })
		let baseline = try entry.encoded().decisions
		func capture(_ acCode: EntropyCode) throws -> SemanticDump {
			try SemanticDump(
				swiftJPEGDecisions: SwiftJPEGFrameDecisions(
					transcode: baseline.transcode,
					coeffOrder: baseline.coeffOrder,
					blockContextMap: baseline.blockContextMap,
					dcCode: baseline.dcCode, acCode: acCode,
					loopFilter: baseline.loopFilter,
					acGroups: baseline.acGroups))
		}
		let invalidOriginalMap = EntropyCode(
			contextMap: [0],
			prefixCodes: baseline.acCode.prefixCodes,
			originalContextMap: [1],
			ansInfoTables: baseline.acCode.ansInfoTables,
			uintConfigurations: nil,
			logAlphabetSize: baseline.acCode.logAlphabetSize)
		#expect(throws: ACEntropyCaptureError.invalidContextMap) {
			try capture(invalidOriginalMap)
		}
		let invalidSelectedTable = EntropyCode(
			contextMap: [UInt8](
				repeating: .max,
				count: baseline.blockContextMap.numContexts
					* (ACContext.nonZeroBuckets + ACContext.zeroDensityCount)),
			prefixCodes: baseline.acCode.prefixCodes,
			ansInfoTables: baseline.acCode.ansInfoTables,
			uintConfigurations: nil,
			logAlphabetSize: baseline.acCode.logAlphabetSize)
		#expect(throws: ACEntropyCaptureError.invalidContextMap) {
			try capture(invalidSelectedTable)
		}
		#expect(throws: ACEntropyCaptureError.invalidTableCount) {
			try capture(EntropyCode(contextMap: [], prefixCodes: []))
		}

		let malformedShape = EntropyCode(
			contextMap: Array(baseline.acCode.contextMap.dropLast()),
			prefixCodes: baseline.acCode.prefixCodes,
			ansInfoTables: baseline.acCode.ansInfoTables,
			uintConfigurations: nil,
			logAlphabetSize: baseline.acCode.logAlphabetSize)
		do {
			_ = try capture(malformedShape)
			Issue.record("expected the JPEG adapter to reject malformed map shape")
		} catch let error as JPEGSemanticCaptureError {
			if case .invalidReference(let reason) = error {
				#expect(reason == "JPEG AC context map shape or label range")
			} else {
				Issue.record("unexpected JPEG capture error: \(error)")
			}
		} catch {
			Issue.record("unexpected capture error: \(error)")
		}
	}

	@Test(
		"the JPEG corpus covers sampling, odd bounds and partial multigroup edges",
	)
	func jpegCorpusCoversSamplingAndEdges() throws {
		#expect(JPEGSemanticCorpusEntry.all.count == 13)
		#expect(JPEGSemanticCorpusEntry.rejectedJPEGFixtures == ["small_411"])
		let sampling = Set(
			try JPEGSemanticCorpusEntry.all.map {
				try JPEGTranscode(
					JPEGParser.parse(
						JPEGSemanticCorpusEntry.jpegBytes($0.jpegFixture))
				)
				.subsampling.channelMode
			})
		#expect(sampling.count >= 5)
		for (name, horizontal, vertical) in [
			("jpeg_flower_513x267_420", 1, 1),
			("jpeg_flower_513x267_422", 1, 0),
			("jpeg_flower_513x267_440", 0, 1),
		] {
			let entry = try #require(
				JPEGSemanticCorpusEntry.all.first { $0.name == name })
			let transcode = try JPEGTranscode(
				JPEGParser.parse(
					JPEGSemanticCorpusEntry.jpegBytes(entry.jpegFixture)))
			#expect(transcode.width == 513 && transcode.height == 267)
			#expect(transcode.subsampling.horizontalShift(0) == horizontal)
			#expect(transcode.subsampling.verticalShift(0) == vertical)
			#expect(transcode.subsampling.horizontalShift(1) == 0)
			#expect(transcode.subsampling.verticalShift(1) == 0)
			#expect(ImageDim(width: 513, height: 267).groupCount == 6)
		}
		#expect(throws: JPEGTranscode.TranscodeError.unsupportedSubsampling) {
			try JPEGTranscode(
				JPEGParser.parse(JPEGParserTests.fixture("small_411")))
		}
	}

	@Test(
		"JPEG corpus references cover applicable categories and exclude rejected inputs",
	)
	func jpegReferencesWellFormed() throws {
		#expect(JPEGSemanticCase.references.count == 172)
		#expect(
			Set(JPEGSemanticCorpusEntry.categories)
				== SemanticDump.decoderObservableCategories)
		#expect(
			JPEGSemanticCorpusEntry.rejectedJPEGFixtures.allSatisfy { rejected in
				!JPEGSemanticCase.references.contains(
					"Tests/JXLEncoderTests/Fixtures/semantic/\(rejected).sem#frame"
				)
			})
	}

	@Test(
		"parsed JPEG component grids cover every encoded block",
	)
	func jpegComponentGridsCoverEncodedBlocks() throws {
		for entry in JPEGSemanticCorpusEntry.all {
			let bytes = try JPEGSemanticCorpusEntry.jpegBytes(entry.jpegFixture)
			let transcode = try JPEGTranscode(JPEGParser.parse(bytes))
			let dim = ImageDim(
				width: transcode.width, height: transcode.height,
				blockAlignment: (
					x: 1 << transcode.subsampling.maxHorizontalShift,
					y: 1 << transcode.subsampling.maxVerticalShift
				))
			for channel in 0..<3 {
				#expect(
					transcode.blocksPerLine(channel: channel)
						== transcode.subsampling.blocksAcross(
							channel: channel,
							fullWidthInBlocks: dim.widthInBlocks))
				#expect(
					transcode.blocksPerColumn(channel: channel)
						== transcode.subsampling.blocksDown(
							channel: channel,
							fullHeightInBlocks: dim.heightInBlocks))
			}
		}
	}

	@Test(
		"Distinct JPEG quantization tables match upstream block contexts")
	func distinctQuantizationTablesMatchUpstreamBlockContexts() throws {
		let transcode = try JPEGTranscode(
			JPEGParser.parse(JPEGSemanticCorpusEntry.jpegBytes("distinct_quant_tables"))
		)
		let reference = try SemanticDump(fixture: "distinct_quant_tables")
		let witness = try SemanticDump(fixture: "distinct_quant_tables_context")
		let actual = JPEGBlockContextMap.compute(transcode)
		let firstSum = transcode.quantTable(channel: 0)[1...5]
			.reduce(0) { $0 + Int($1) }
		let lumaSum = transcode.quantTable(channel: 1)[1...5]
			.reduce(0) { $0 + Int($1) }
		let crSum = transcode.quantTable(channel: 2)[1...5]
			.reduce(0) { $0 + Int($1) }
		#expect(firstSum == 5)
		#expect(lumaSum == 600)
		#expect(crSum == 800)
		#expect(firstSum != lumaSum && firstSum != crSum)
		let firstThresholds = JPEGBlockContextMap.computeThresholds(
			counts: dcHistogram(transcode), total: lumaBlockCount(transcode),
			qtSum: firstSum)
		let lumaThresholds = JPEGBlockContextMap.computeThresholds(
			counts: dcHistogram(transcode), total: lumaBlockCount(transcode),
			qtSum: lumaSum)
		#expect(firstThresholds.count != lumaThresholds.count)
		#expect(actual.thresholds == firstThresholds)
		#expect(
			reference.fields["block_context.dc_thresholds.c1"]
				== .integers(firstThresholds.map(Int64.init)))
		#expect(
			reference.fields["block_context.ctx_map"]
				== .integers(actual.contextMap.map(Int64.init)))
		#expect(
			reference.fields["block_context.num_ctxs"]
				== .integers([Int64(actual.numContexts)]))
		#expect(
			witness.fields["jpeg_context.reconstructed_coefficients_exact"]
				== .integers([1]))
		let context = try SwiftJPEGSemanticEncoding.contextWitness(
			transcode, reference: reference)
		let (expectedContext, expectedCfL) = Self.splitContextWitness(witness)
		#expect(context.fields == expectedContext)
		#expect(Self.colorCorrelationFields(transcode) == expectedCfL)
	}

	private static func splitContextWitness(_ witness: SemanticDump) -> (
		context: [String: SemanticDump.Values], cfl: [String: SemanticDump.Values]
	) {
		let fields = witness.fields.filter {
			$0.key != "jpeg_context.reconstructed_coefficients_exact"
		}
		return (
			fields.filter { !$0.key.hasPrefix("jpeg_cfl.") },
			fields.filter { $0.key.hasPrefix("jpeg_cfl.") }
		)
	}

	private static func colorCorrelationFields(
		_ transcode: JPEGTranscode
	) -> [String: SemanticDump.Values] {
		let dim = ImageDim(
			width: transcode.width, height: transcode.height,
			blockAlignment: (
				x: 1 << transcode.subsampling.maxHorizontalShift,
				y: 1 << transcode.subsampling.maxVerticalShift
			))
		var data = DCGroupData(
			widthInBlocks: dim.widthInBlocks, heightInBlocks: dim.heightInBlocks)
		transcode.populateColorCorrelation(data: &data, blockX0: 0, blockY0: 0)
		return [
			"jpeg_cfl.map_size": .integers([
				Int64(data.cmapWidth), Int64(data.cmapHeight),
			]),
			"jpeg_cfl.ytox_map": .integers(data.ytoxMap.map(Int64.init)),
			"jpeg_cfl.ytob_map": .integers(data.ytobMap.map(Int64.init)),
		]
	}

	private func dcHistogram(_ transcode: JPEGTranscode) -> [Int] {
		var counts = [Int](repeating: 0, count: 2048)
		for y in 0..<transcode.blocksPerColumn(channel: 1) {
			for x in 0..<transcode.blocksPerLine(channel: 1) {
				let dc = UInt32(
					truncatingIfNeeded: Int(
						transcode.dc(channel: 1, x: x, y: y)) + 1024)
				counts[Int(min(dc, 2047))] += 1
			}
		}
		return counts
	}

	private func lumaBlockCount(_ transcode: JPEGTranscode) -> Int {
		transcode.blocksPerLine(channel: 1) * transcode.blocksPerColumn(channel: 1)
	}

	@Test(
		"JPEG tokens at sampled chroma positions share the luma DC bucket",
	)
	func jpegContextsShareLumaDCBucketAtSampledChromaPositions() throws {
		for suffix in ["420", "422", "440"] {
			let name = "jpeg_flower_513x267_\(suffix)"
			let entry = try #require(
				JPEGSemanticCorpusEntry.all.first { $0.name == name })
			let transcode = try JPEGTranscode(
				JPEGParser.parse(
					JPEGSemanticCorpusEntry.jpegBytes(entry.jpegFixture)))
			let reference = try SemanticDump(fixture: name)
			let expected = try SemanticDump(fixture: "\(name)_context")
			let actual = try SwiftJPEGSemanticEncoding.contextWitness(
				transcode, reference: reference)
			#expect(
				expected.fields["jpeg_context.reconstructed_coefficients_exact"]
					== .integers([1]))
			let (expectedContext, expectedCfL) = Self.splitContextWitness(expected)
			#expect(actual.fields == expectedContext, "\(name) context witness differs")
			#expect(
				Self.colorCorrelationFields(transcode) == expectedCfL,
				"\(name) CfL map differs")
			#expect(expected.fields["jpeg_context.group_count"] == .integers([6]))
			#expect(expected.fields["jpeg_context.bucket_count"] == .integers([3]))
			let distinguishing = suffix == "420" ? 608 : suffix == "422" ? 636 : 644
			let equalities = suffix == "440" ? 3 : 9
			#expect(
				expected.fields["jpeg_context.distinguishing_chroma_positions"]
					== .integers([Int64(distinguishing)]))
			#expect(
				expected.fields["jpeg_context.threshold_equalities"]
					== .integers([Int64(equalities)]))
		}
	}

	@Test(
		"JPEG chroma tokens read luma DC at luma's subsampled position where luma codes no block",
	)
	func jpegContextsReadSubsampledLumaDCWhereLumaCodesNoBlock() throws {
		let name = "jpeg_tiles_736x720_luma_subsampled"
		let entry = try #require(
			JPEGSemanticCorpusEntry.all.first { $0.name == name })
		let transcode = try JPEGTranscode(
			JPEGParser.parse(
				JPEGSemanticCorpusEntry.jpegBytes(entry.jpegFixture)))
		let subsampling = transcode.subsampling
		#expect(subsampling.horizontalShift(1) == 1 && subsampling.verticalShift(1) == 1)
		for chroma in [0, 2] {
			#expect(
				subsampling.horizontalShift(chroma) == 0
					&& subsampling.verticalShift(chroma) == 0)
		}
		let reference = try SemanticDump(fixture: name)
		let expected = try SemanticDump(fixture: "\(name)_context")
		let actual = try SwiftJPEGSemanticEncoding.contextWitness(
			transcode, reference: reference)
		#expect(
			expected.fields["jpeg_context.reconstructed_coefficients_exact"]
				== .integers([1]))
		let (expectedContext, expectedCfL) = Self.splitContextWitness(expected)
		#expect(actual.fields == expectedContext, "\(name) context witness differs")
		#expect(Self.colorCorrelationFields(transcode) == expectedCfL)
		#expect(expected.fields["jpeg_context.group_count"] == .integers([9]))
		#expect(expected.fields["jpeg_context.bucket_count"] == .integers([3]))

		// The witness separates luma's own DC from the DC-0 fallback only if
		// some chroma block, at a position where luma codes none, lands in a
		// different context under the two.
		guard
			case .integers(let thresholds)? = reference.fields[
				"block_context.dc_thresholds.c1"],
			case .integers(let contextMap)? = reference.fields["block_context.ctx_map"],
			case .integers(let contextCount)? = reference.fields[
				"block_context.num_ctxs"]
		else {
			Issue.record("\(name) reference lacks block_context")
			return
		}
		let map = JPEGBlockContextMap.Result(
			thresholds: thresholds.map(Int.init),
			contextMap: contextMap.map(UInt8.init),
			numContexts: Int(contextCount[0]))
		let fallbackBucket = map.bucket(dc: transcode.codedDC(0, channel: 1))
		var separating = 0
		for y in 0..<transcode.blocksPerColumn(channel: 0) {
			for x in 0..<transcode.blocksPerLine(channel: 0)
			where !subsampling.codesBlock(channel: 1, blockX: x, blockY: y) {
				let bucket = map.bucket(
					dc: transcode.dc(
						channel: 1,
						x: subsampling.subsampledX(channel: 1, blockX: x),
						y: subsampling.subsampledY(channel: 1, blockY: y)))
				for channel in [0, 2]
				where map.category(channel: channel, dcBucket: bucket)
					!= map.category(channel: channel, dcBucket: fallbackBucket)
				{
					separating += 1
				}
			}
		}
		#expect(separating > 0)
	}

	@Test(
		"DC buckets advance only when the DC value is strictly greater than a threshold",
	)
	func jpegDCBucketBoundaryUsesStrictGreaterThan() throws {
		let thresholds = [-3, 0, 7]
		let values: [Int32] = [-4, -3, -2, -1, 0, 1, 6, 7, 8]
		let dump = try SwiftJPEGSemanticEncoding.dcBoundaryWitness(
			thresholds: thresholds, dc: values)
		#expect(
			dump.fields["jpeg_context.boundary"]
				== .integers([
					-4, 0, -3, 0, -2, 1, -1, 1, 0, 1, 1, 2,
					6, 2, 7, 2, 8, 3,
				]))
	}
}
