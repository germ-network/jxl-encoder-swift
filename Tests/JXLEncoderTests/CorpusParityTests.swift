#if os(macOS) && !targetEnvironment(macCatalyst)
	import CoreGraphics
	import Foundation
	import ImageIO
	import Testing

	@testable import JXLEncoder

	/// Swift against the pinned libjxl encoder API at effort 4 (`jxl-harness
	/// encode` and `encode-jpeg`) over the corpus `Reference/make_corpus.sh`
	/// writes. Every case must be byte-identical unless
	/// `Reference/corpus-parity-divergences.tsv` lists it; a listed case must
	/// still differ, decode to the same semantic dump apart from section
	/// placement, and stay within its pixel bound. macOS only, because the corpus
	/// is drawn through CoreGraphics.
	@Suite("Corpus parity with libjxl")
	struct CorpusParityTests {
		static let harness = ProcessInfo.processInfo.environment["JXL_HARNESS_PATH"]
		static let images = [
			"bliznaca", "flower", "gradient", "hopper", "macan", "riaphoto",
		]
		static let distances: [Float] = [0.5, 1, 1.5, 2, 2.5, 3, 4, 6, 10]
		static let jpegs = ["recomp_420", "recomp_444"]
		static let placementFields: Set<String> = [
			"entropy_layout.section_offsets", "entropy_layout.section_sizes",
		]

		struct Case: Sendable, Hashable, CustomStringConvertible,
			CustomTestStringConvertible
		{
			var image: String
			var distance: Float
			var description: String { "\(image) d\(distance)" }
			var testDescription: String { description }
		}

		static let cases = images.flatMap { image in
			distances.map { Case(image: image, distance: $0) }
		}

		struct Divergence {
			var maxSampleDelta: Double
			var reason: String
		}

		static var corpus: URL {
			RepositoryLayout.root.appendingPathComponent("Reference/build/corpus")
		}

		/// Rows are `image<TAB>distance<TAB>max_sample_delta<TAB>reason`;
		/// `max_sample_delta` bounds |Swift - libjxl| over decoded samples on 0-255.
		static func divergences() throws -> [Case: Divergence] {
			let url = RepositoryLayout.root.appendingPathComponent(
				"Reference/corpus-parity-divergences.tsv")
			var result: [Case: Divergence] = [:]
			for line in try String(contentsOf: url, encoding: .utf8)
				.split(separator: "\n")
			where !line.hasPrefix("#") {
				let columns = line.split(
					separator: "\t", omittingEmptySubsequences: false)
				guard columns.count == 4, let distance = Float(String(columns[1])),
					let bound = Double(String(columns[2])), !columns[3].isEmpty
				else { throw ParityFailure("malformed divergence row: \(line)") }
				let key = Case(image: String(columns[0]), distance: distance)
				guard cases.contains(key), result[key] == nil else {
					throw ParityFailure(
						"divergence row is not a unique corpus case: \(line)"
					)
				}
				result[key] = Divergence(
					maxSampleDelta: bound, reason: String(columns[3]))
			}
			return result
		}

		@Test(
			"the divergence list names unique corpus cases with reasons",
			.enabled(if: PackageCheckout.isAvailable))
		func divergenceListIsWellFormed() throws {
			_ = try Self.divergences()
		}

		@Test(.enabled(if: harness != nil), .timeLimit(.minutes(10)), arguments: cases)
		func pixelEncodingMatchesLibjxl(_ parity: Case) throws {
			let harness = try #require(Self.harness)
			let image = try Self.load(parity.image)
			let work = try Self.workDirectory()
			defer { try? FileManager.default.removeItem(at: work) }
			// The harness reads the same RGB8 buffer Swift encodes, so host colour
			// management in the PNGs affects both sides alike.
			let ppm = work.appendingPathComponent("input.ppm")
			let referenceURL = work.appendingPathComponent("reference.jxl")
			try
				(Data("P6\n\(image.width) \(image.height)\n255\n".utf8)
				+ Data(image.samples))
				.write(to: ppm)
			try Self.run(
				harness,
				["encode", ppm.path, "\(parity.distance)", referenceURL.path])
			let reference = [UInt8](try Data(contentsOf: referenceURL))
			let swift = try Encoder.encode(image, distance: parity.distance)

			guard let divergence = try Self.divergences()[parity] else {
				if swift != reference {
					let comparison = try Self.compare(
						swift, reference, harness: harness)
					Issue.record(
						"\(parity) bytes differ: \(comparison.summary(swift, reference))"
					)
				}
				return
			}
			try #require(
				swift != reference,
				"\(parity) is byte-identical: delete its divergence row (\(divergence.reason))"
			)
			let comparison = try Self.compare(swift, reference, harness: harness)
			#expect(
				comparison.semanticFields.subtracting(Self.placementFields).isEmpty,
				"\(parity) semantic fields differ: \(comparison.semanticFields.sorted())"
			)
			#expect(
				comparison.maxSampleDelta <= divergence.maxSampleDelta,
				"\(parity) max sample delta \(comparison.maxSampleDelta)")
		}

		@Test(.enabled(if: harness != nil), .timeLimit(.minutes(2)), arguments: jpegs)
		func jpegRecompressionMatchesLibjxl(_ name: String) throws {
			let harness = try #require(Self.harness)
			let source = Self.corpus.appendingPathComponent("\(name).jpg")
			let work = try Self.workDirectory()
			defer { try? FileManager.default.removeItem(at: work) }
			let referenceURL = work.appendingPathComponent("reference.jxl")
			try Self.run(harness, ["encode-jpeg", source.path, referenceURL.path])
			let reference = [UInt8](try Data(contentsOf: referenceURL))
			let swift = try #require(
				try Encoder.recompressJPEG([UInt8](Data(contentsOf: source))))
			#expect(
				swift == reference,
				"\(name): \(Comparison.firstDifference(swift, reference))")
		}

		struct Comparison {
			var semanticFields: Set<String>
			var maxSampleDelta: Double

			static func firstDifference(_ swift: [UInt8], _ reference: [UInt8])
				-> String
			{
				let offset =
					zip(swift, reference).enumerated().first {
						$0.element.0 != $0.element.1
					}?
					.offset ?? min(swift.count, reference.count)
				return
					"\(swift.count) vs \(reference.count) bytes, first difference at byte \(offset)"
			}

			func summary(_ swift: [UInt8], _ reference: [UInt8]) -> String {
				"\(Self.firstDifference(swift, reference)), semantic fields "
					+ "\(semanticFields.sorted()), max sample delta \(maxSampleDelta)"
			}
		}

		static func compare(_ swift: [UInt8], _ reference: [UInt8], harness: String) throws
			-> Comparison
		{
			let work = try workDirectory()
			defer { try? FileManager.default.removeItem(at: work) }
			var dumps: [[String: SemanticDump.Values]] = []
			for (name, bytes) in [("swift", swift), ("reference", reference)] {
				let url = work.appendingPathComponent("\(name).jxl")
				try Data(bytes).write(to: url)
				var fields: [String: SemanticDump.Values] = [:]
				for categories in [
					[String](), ["entropy_layout", "epf_sharpness"],
				] {
					let text = try run(
						harness, ["dump", url.path] + categories)
					fields.merge(try SemanticDump(parsing: text).fields) { $1 }
				}
				// The harness dumps modular_code only for a frame with a global tree.
				if let text = try? run(harness, ["dump", url.path, "modular_code"])
				{
					fields.merge(try SemanticDump(parsing: text).fields) { $1 }
				} else {
					fields["modular_code.unavailable"] = .integers([1])
				}
				dumps.append(fields)
			}
			let keys = Set(dumps[0].keys).union(dumps[1].keys)
			let djxl = URL(fileURLWithPath: harness).deletingLastPathComponent()
				.appendingPathComponent("libjxl/tools/djxl").path
			let left = try ExternalDecoder.decodePixels(swift, binary: djxl)
			let right = try ExternalDecoder.decodePixels(reference, binary: djxl)
			guard left.samples.count == right.samples.count else {
				throw ParityFailure("decoded sizes differ")
			}
			let delta = zip(left.samples, right.samples).reduce(0.0) {
				max($0, Double(abs($1.0 - $1.1)) * 255)
			}
			return Comparison(
				semanticFields: keys.filter { dumps[0][$0] != dumps[1][$0] },
				maxSampleDelta: delta)
		}

		/// RGB8 exactly as `Reference/tools/make_corpus.swift` redraws it.
		static func load(_ name: String) throws -> ImageBuffer {
			let url = corpus.appendingPathComponent("\(name).png")
			guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
				let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
			else {
				throw ParityFailure(
					"missing \(url.path): run LIBJXL_DIR=<pinned libjxl> Reference/make_corpus.sh"
				)
			}
			let (width, height) = (image.width, image.height)
			var rgbx = [UInt8](repeating: 0, count: width * height * 4)
			try rgbx.withUnsafeMutableBytes { buffer in
				guard
					let context = CGContext(
						data: buffer.baseAddress, width: width,
						height: height,
						bitsPerComponent: 8, bytesPerRow: width * 4,
						space: CGColorSpace(name: CGColorSpace.sRGB)!,
						bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
				else { throw ParityFailure("cannot draw \(name)") }
				context.draw(
					image, in: CGRect(x: 0, y: 0, width: width, height: height))
			}
			var rgb = [UInt8]()
			rgb.reserveCapacity(width * height * 3)
			for pixel in 0..<(width * height) {
				rgb.append(contentsOf: rgbx[pixel * 4..<pixel * 4 + 3])
			}
			return try ImageBuffer(width: width, height: height, samples: rgb)
		}

		static func workDirectory() throws -> URL {
			let url = FileManager.default.temporaryDirectory
				.appendingPathComponent("corpus-parity-\(UUID().uuidString)")
			try FileManager.default.createDirectory(
				at: url, withIntermediateDirectories: true)
			return url
		}

		@discardableResult
		static func run(_ executable: String, _ arguments: [String]) throws -> String {
			let process = Process()
			process.executableURL = URL(fileURLWithPath: executable)
			process.arguments = arguments
			let output = Pipe()
			process.standardOutput = output
			try process.run()
			let data = output.fileHandleForReading.readDataToEndOfFile()
			process.waitUntilExit()
			guard process.terminationStatus == 0 else {
				throw ParityFailure(
					"\(([executable] + arguments).joined(separator: " ")) exited \(process.terminationStatus)"
				)
			}
			return String(decoding: data, as: UTF8.self)
		}

		struct ParityFailure: Error, CustomStringConvertible {
			var description: String
			init(_ description: String) { self.description = description }
		}
	}
#endif
