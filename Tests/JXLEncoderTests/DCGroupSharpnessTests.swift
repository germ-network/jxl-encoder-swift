import Foundation
import Testing

@testable import JXLEncoder

struct SharpnessProofCase: Sendable {
	enum Consumer: Hashable, Sendable {
		case selectedSharpnessTokens
		case jpegSharpnessMatchesReference
		case actualJPEGSharpnessCrossCheck
	}

	let fixture: String
	let jpegInput: String?
	let sourceWidth: Int
	let sourceHeight: Int
	let componentSampling: [Int]
	let widthInBlocks: Int
	let heightInBlocks: Int
	let sharpness: UInt8
	let decision: String
	let consumers: Set<Consumer>

	var reference: String {
		"Tests/JXLEncoderTests/Fixtures/semantic/\(fixture).sem#epf_sharpness"
	}

	static let all: [Self] = [
		.init(
			fixture: "sharpness_pixel_edge", jpegInput: nil,
			sourceWidth: 32, sourceHeight: 32, componentSampling: [],
			widthInBlocks: 4, heightInBlocks: 4, sharpness: 4, decision: "DG-08",
			consumers: [.selectedSharpnessTokens]),
		.init(
			fixture: "sharpness_jpeg_444", jpegInput: "small_444",
			sourceWidth: 37, sourceHeight: 23,
			componentSampling: [1, 1, 1, 1, 1, 1],
			widthInBlocks: 5, heightInBlocks: 3, sharpness: 0, decision: "DG-12",
			consumers: [.jpegSharpnessMatchesReference, .actualJPEGSharpnessCrossCheck]),
		.init(
			fixture: "sharpness_jpeg_422", jpegInput: "small_422",
			sourceWidth: 37, sourceHeight: 23,
			componentSampling: [2, 1, 1, 1, 1, 1],
			widthInBlocks: 6, heightInBlocks: 3, sharpness: 0, decision: "DG-12",
			consumers: [.jpegSharpnessMatchesReference, .actualJPEGSharpnessCrossCheck]),
		.init(
			fixture: "sharpness_jpeg_440", jpegInput: "small_440",
			sourceWidth: 37, sourceHeight: 23,
			componentSampling: [1, 2, 1, 1, 1, 1],
			widthInBlocks: 5, heightInBlocks: 4, sharpness: 0, decision: "DG-12",
			consumers: [.jpegSharpnessMatchesReference, .actualJPEGSharpnessCrossCheck]),
		.init(
			fixture: "sharpness_jpeg_420_odd", jpegInput: "hopper_420_odd",
			sourceWidth: 101, sourceHeight: 67,
			componentSampling: [2, 2, 1, 1, 1, 1],
			widthInBlocks: 14, heightInBlocks: 10, sharpness: 0, decision: "DG-12",
			consumers: [.jpegSharpnessMatchesReference, .actualJPEGSharpnessCrossCheck]),
		.init(
			fixture: "sharpness_jpeg_gray_odd", jpegInput: "hopper_gray_odd",
			sourceWidth: 101, sourceHeight: 67, componentSampling: [1, 1],
			widthInBlocks: 13, heightInBlocks: 9, sharpness: 0, decision: "DG-12",
			consumers: [.jpegSharpnessMatchesReference, .actualJPEGSharpnessCrossCheck]),
		.init(
			fixture: "sharpness_jpeg_flower_513x267_420",
			jpegInput: "jpeg_flower_513x267_420", sourceWidth: 513,
			sourceHeight: 267, componentSampling: [2, 2, 1, 1, 1, 1],
			widthInBlocks: 66, heightInBlocks: 34, sharpness: 0, decision: "DG-12",
			consumers: [.jpegSharpnessMatchesReference, .actualJPEGSharpnessCrossCheck]),
		.init(
			fixture: "sharpness_jpeg_flower_513x267_440",
			jpegInput: "jpeg_flower_513x267_440", sourceWidth: 513,
			sourceHeight: 267, componentSampling: [1, 2, 1, 1, 1, 1],
			widthInBlocks: 65, heightInBlocks: 34, sharpness: 0, decision: "DG-12",
			consumers: [.jpegSharpnessMatchesReference, .actualJPEGSharpnessCrossCheck]),
	]

	func verifies(
		_ candidate: String, consumer: Consumer
	) -> Bool {
		guard candidate == reference, consumers.contains(consumer),
			let dump = try? SemanticDump(fixture: fixture),
			case .integers(let dimensions)? = dump.fields["epf_sharpness.dimensions"],
			case .integers(let values)? = dump.fields["epf_sharpness.values"],
			dimensions == [Int64(widthInBlocks), Int64(heightInBlocks)],
			values.count == widthInBlocks * heightInBlocks,
			values.allSatisfy({ $0 == Int64(sharpness) }),
			let data = try? dcGroupData(),
			let tokens = try? DCGroupSharpnessTests.tokens(
				data: data, jpegTranscode: jpegInput != nil)
		else { return false }
		return tokensMatchNative(tokens, values: values)
	}

	/// A pixel frame predicts each sharpness sample from its neighbour, so the
	/// samples are the running sum of the residuals; a JPEG transcode's
	/// metadata leaf predicts zero, so the residuals are the samples.
	func tokensMatchNative(_ tokens: [Token], values: [Int64]) -> Bool {
		let suffix = tokens.suffix(values.count)
		var decoded: [Int64] = []
		var running: Int64 = 0
		for token in suffix {
			let residual = Int64(
				Int32(bitPattern: (token.value >> 1) ^ (0 &- (token.value & 1))))
			running = jpegInput == nil ? running + residual : residual
			decoded.append(running)
		}
		return suffix.count == values.count && decoded == values
	}

	func dcGroupData() throws -> DCGroupData {
		guard let jpegInput else {
			guard sourceWidth == widthInBlocks * 8,
				sourceHeight == heightInBlocks * 8
			else { throw SharpnessProofError.inputMismatch(fixture) }
			return DCGroupData(
				widthInBlocks: widthInBlocks, heightInBlocks: heightInBlocks)
		}
		let image = try JPEGParser.parse(
			JPEGSemanticCorpusEntry.jpegBytes(jpegInput))
		guard image.width == sourceWidth, image.height == sourceHeight,
			image.components.flatMap({
				[$0.horizontalSampling, $0.verticalSampling]
			})
				== componentSampling
		else { throw SharpnessProofError.inputMismatch(fixture) }
		let groups = Encoder.jpegDCGroups(try JPEGTranscode(image))
		guard groups.count == 1, groups[0].widthInBlocks == widthInBlocks,
			groups[0].heightInBlocks == heightInBlocks
		else { throw SharpnessProofError.inputMismatch(fixture) }
		return groups[0]
	}
}

enum SharpnessProofError: Error { case inputMismatch(String) }

@Suite("DC group sharpness")
struct DCGroupSharpnessTests {
	static func dump(_ fixture: String) throws -> SemanticDump {
		try SemanticDump(fixture: fixture)
	}

	static func decodedSharpness(_ dump: SemanticDump) throws -> (
		dimensions: [Int64], values: [Int64]
	) {
		guard case .integers(let dimensions)? = dump.fields["epf_sharpness.dimensions"],
			case .integers(let values)? = dump.fields["epf_sharpness.values"]
		else {
			throw SemanticDumpError.malformedLine(
				line: 0, reason: "missing sharpness fields")
		}
		return (dimensions, values)
	}

	static func tokens(data: DCGroupData, jpegTranscode: Bool = false) throws -> [Token] {
		let tree = ContextTree.prepare(
			groups: [data], quantTable: jpegTranscode ? .unitTables : nil)
		return try DCGroupEncoder.metadataTokenStream(
			data: data, streamID: 1 + 2 * tree.dcGroupCount, tree: tree)
	}

	@Test("metadata emits the selected sharpness on every full-grid block")
	func selectedSharpnessTokens() throws {
		let samplingModes: [([Int], [Int])] = [
			([1, 1, 1], [1, 1, 1]),
			([2, 1, 1], [1, 1, 1]),
			([1, 1, 1], [2, 1, 1]),
			([2, 1, 1], [2, 1, 1]),
		]
		for (horizontal, vertical) in samplingModes {
			let subsampling = try #require(
				ChromaSubsampling.fromJPEG(
					horizontalSampling: horizontal, verticalSampling: vertical))
			let defaultData = DCGroupData(
				widthInBlocks: 5, heightInBlocks: 3, subsampling: subsampling)
			#expect(defaultData.epfSharpness == 4)
			let baseline = try Self.tokens(data: defaultData)
			let suffixCount = 5 * 3
			let prefixCount = baseline.count - suffixCount
			for sharpness in [UInt8(0), 4, 7] {
				let data = DCGroupData(
					widthInBlocks: 5, heightInBlocks: 3,
					subsampling: subsampling, epfSharpness: sharpness)
				let emitted = try Self.tokens(data: data)
				#expect(emitted.count == baseline.count)
				#expect(
					Array(emitted.prefix(prefixCount))
						== Array(baseline.prefix(prefixCount)))
				#expect(
					emitted.suffix(suffixCount).map(\.value)
						== [packSigned(Int32(sharpness))]
						+ [UInt32](repeating: 0, count: suffixCount - 1))
			}
			let tree = ContextTree.prepare(
				groups: [DCGroupData(widthInBlocks: 5, heightInBlocks: 3)],
				quantTable: nil)
			let baseStreams = try DCGroupEncoder.tokenStreams(
				data: defaultData, groupIndex: 0, tree: tree)
			let code = SectionOptimizer.modularCode(
				tokenStreams: [baseStreams.dc + baseStreams.metadata],
				contextCount: tree.contextCount, extraDCPrecision: 0)
			// The DC stream and the raw header and count fields around it,
			// with the sharpness-bearing metadata stream left empty.
			func section(_ sharpness: UInt8) throws -> [UInt8] {
				let data = DCGroupData(
					widthInBlocks: 5, heightInBlocks: 3,
					subsampling: subsampling, epfSharpness: sharpness)
				let streams = try DCGroupEncoder.tokenStreams(
					data: data, groupIndex: 0, tree: tree)
				var writer = BitWriter()
				try DCGroupEncoder.write(
					data: data, streams: (dc: streams.dc, metadata: []),
					code: code, writer: &writer)
				writer.zeroPadToByte()
				return writer.bytes
			}
			let sections = try [UInt8(0), 4, 7].map(section)
			#expect(sections[0] == sections[1] && sections[1] == sections[2])
		}

		let pixel = try Self.decodedSharpness(Self.dump("sharpness_pixel_edge"))
		let pixelData = DCGroupData(widthInBlocks: 4, heightInBlocks: 4)
		#expect(pixelData.epfSharpness == 4)
		let pixelTokens = try Self.tokens(data: pixelData)
		#expect(pixel.dimensions == [4, 4])
		#expect(
			SharpnessProofCase.all[0].tokensMatchNative(
				pixelTokens, values: pixel.values))
		#expect(
			SharpnessProofCase.all[0].verifies(
				SharpnessProofCase.all[0].reference,
				consumer: .selectedSharpnessTokens))
	}

	@Test("JPEG metadata matches pinned native sharpness across sampling and grayscale")
	func jpegSharpnessMatchesReference() throws {
		for proof in SharpnessProofCase.all where proof.jpegInput != nil {
			#expect(
				proof.verifies(
					proof.reference, consumer: .jpegSharpnessMatchesReference))
			let reference = try Self.decodedSharpness(Self.dump(proof.fixture))
			#expect(
				reference.dimensions == [
					Int64(proof.widthInBlocks), Int64(proof.heightInBlocks),
				])
			#expect(
				reference.values.count == proof.widthInBlocks * proof.heightInBlocks
			)
			#expect(reference.values.allSatisfy { $0 == Int64(proof.sharpness) })
			let tokens = try Self.tokens(
				data: proof.dcGroupData(), jpegTranscode: proof.jpegInput != nil)
			let altered =
				Array(tokens.dropLast()) + [
					Token(
						context: 0,
						value: packSigned(Int32(proof.sharpness + 1)))
				]
			#expect(!proof.tokensMatchNative(altered, values: reference.values))
		}
	}

	@Test(
		"native decoding observes actual JPEG sharpness",
		.enabled(
			if: ProcessInfo.processInfo.environment["JXL_SHARPNESS_EXPORT_DIR"] != nil
				|| ProcessInfo.processInfo.environment["JXL_SHARPNESS_CHECK_DIR"]
					!= nil
		))
	func actualJPEGSharpnessCrossCheck() throws {
		let exportPath = ProcessInfo.processInfo.environment["JXL_SHARPNESS_EXPORT_DIR"]
		let checkPath = ProcessInfo.processInfo.environment["JXL_SHARPNESS_CHECK_DIR"]
		#expect((exportPath == nil) != (checkPath == nil))
		if let exportPath {
			let directory = URL(fileURLWithPath: exportPath, isDirectory: true)
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			for proof in SharpnessProofCase.all where proof.jpegInput != nil {
				guard let jpegInput = proof.jpegInput else { continue }
				let transcode = try JPEGTranscode(
					JPEGParser.parse(
						JPEGSemanticCorpusEntry.jpegBytes(jpegInput))
				)
				let path = directory.appendingPathComponent(
					"\(proof.fixture)-optimized.jxl")
				try Data(Encoder.encodeJPEG(transcode)).write(to: path)
			}
			return
		}

		let directory = URL(fileURLWithPath: try #require(checkPath), isDirectory: true)
		for proof in SharpnessProofCase.all where proof.jpegInput != nil {
			let expected = try Self.dump(proof.fixture)
			for suffix in ["optimized"] {
				let actual = try SemanticDump(
					parsing: String(
						contentsOf: directory.appendingPathComponent(
							"\(proof.fixture)-\(suffix).epf.sem"),
						encoding: .utf8))
				#expect(actual == expected)
				#expect(
					proof.verifies(
						proof.reference,
						consumer: .actualJPEGSharpnessCrossCheck))
			}
		}
	}

	@Test("sharpness fixture proofs require consumed exact comparisons")
	func sharpnessProofReferences() throws {
		for proof in SharpnessProofCase.all {
			let consumer: SharpnessProofCase.Consumer =
				proof.jpegInput == nil
				? .selectedSharpnessTokens : .jpegSharpnessMatchesReference
			#expect(proof.verifies(proof.reference, consumer: consumer))
			#expect(!proof.verifies(proof.reference + "-other", consumer: consumer))
			let wrongConsumer: SharpnessProofCase.Consumer =
				proof.jpegInput == nil
				? .actualJPEGSharpnessCrossCheck : .selectedSharpnessTokens
			#expect(!proof.verifies(proof.reference, consumer: wrongConsumer))
			let tokens = try Self.tokens(
				data: proof.dcGroupData(), jpegTranscode: proof.jpegInput != nil)
			let altered =
				Array(tokens.dropLast()) + [
					Token(
						context: 0,
						value: packSigned(Int32(proof.sharpness + 1)))
				]
			let native = try Self.decodedSharpness(Self.dump(proof.fixture))
			#expect(!proof.tokensMatchNative(altered, values: native.values))
			#expect(
				!proof.verifies(
					"Tests/JXLEncoderTests/Fixtures/semantic/\(proof.fixture).sem#epf",
					consumer: consumer
				))
		}
	}

	@Test("production JPEG DC groups signal zero sharpness")
	func jpegDCGroupsSignalZeroSharpness() throws {
		for proof in SharpnessProofCase.all {
			guard let jpegInput = proof.jpegInput else { continue }
			let transcode = try JPEGTranscode(
				JPEGParser.parse(JPEGSemanticCorpusEntry.jpegBytes(jpegInput)))
			let groups = Encoder.jpegDCGroups(transcode)
			#expect(!groups.isEmpty)
			#expect(groups.allSatisfy { $0.epfSharpness == 0 })
		}
	}
}
