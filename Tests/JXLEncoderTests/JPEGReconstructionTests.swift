import Foundation
import Testing

@testable import JXLEncoder

/// The parser keeps every fact libjxl `JPEGData` records, each pinned on a
/// fixture or a byte-level edit that exercises it.
@Suite("JPEG reconstruction retention")
struct JPEGReconstructionRetentionTests {
	static func parse(_ name: String) throws -> JPEGImage {
		try JPEGParser.parse(JPEGParserTests.fixture(name))
	}

	@Test("marker order lists every marker after SOI, with 0xFF for skipped bytes")
	func markerOrderListsEveryMarker() throws {
		let plain = try Self.parse("small_444")
		#expect(
			plain.reconstruction.markerOrder
				== [0xE0, 0xDB, 0xDB, 0xC0, 0xC4, 0xC4, 0xC4, 0xC4, 0xDA, 0xD9])
		let filled = try Self.parse("jbrd_fill")
		#expect(
			filled.reconstruction.markerOrder
				== [
					0xE0, 0xFF, 0xDB, 0xDB, 0xC0, 0xFF, 0xC4, 0xC4, 0xC4, 0xC4,
					0xDA, 0xD9,
				])
		// A standalone RST between headers is a marker of its own; the restart
		// markers inside the scan are not.
		var withRST = try JPEGParserTests.fixture("small_444")
		withRST.insert(contentsOf: [0xFF, 0xD0], at: 2)
		#expect(
			try JPEGParser.parse(withRST).reconstruction.markerOrder.prefix(3)
				== [0xD0, 0xE0, 0xDB])
		let restarts = try Self.parse("hopper_420_restart")
		#expect(
			!restarts.reconstruction.markerOrder.contains { (0xD0...0xD7).contains($0) }
		)
	}

	@Test("inter-marker data keeps each skipped run, fill bytes included")
	func interMarkerDataKeepsSkippedRuns() throws {
		#expect(try Self.parse("small_444").reconstruction.interMarkerData.isEmpty)
		#expect(
			try Self.parse("jbrd_fill").reconstruction.interMarkerData
				== [[0xFF, 0xFF], [0x00, 0xAA, 0x55]])
		// Bytes between a scan's last used byte and the next marker are a run too.
		var afterScan = try JPEGParserTests.fixture("small_444")
		afterScan.insert(contentsOf: [0x00, 0xAA], at: afterScan.count - 2)
		let parsed = try JPEGParser.parse(afterScan).reconstruction
		#expect(parsed.markerOrder.suffix(3) == [0xDA, 0xFF, 0xD9])
		#expect(parsed.interMarkerData == [[0x00, 0xAA]])
	}

	@Test("tail data keeps the bytes after EOI")
	func tailDataKeepsBytesAfterEOI() throws {
		#expect(try Self.parse("small_444").reconstruction.tailData.isEmpty)
		#expect(
			try Self.parse("jbrd_tail").reconstruction.tailData
				== [0xDE, 0xAD, 0xBE, 0xEF, 0x00])
	}

	@Test("APP and COM segments keep marker, length and payload in file order")
	func appAndCOMSegmentsKeepWireBytes() throws {
		let plain = try JPEGParserTests.fixture("small_444")
		let jfif = Array(plain[3..<20])
		#expect(try JPEGParser.parse(plain).reconstruction.appData == [jfif])
		#expect(try JPEGParser.parse(plain).reconstruction.comData.isEmpty)

		let comment = try Self.parse("jbrd_com").reconstruction
		let text = Array("jbrd fixture comment".utf8)
		#expect(comment.comData == [[0xFE, 0x00, UInt8(text.count + 2)] + text])
		#expect(comment.appData == [jfif])

		let xmp = try Self.parse("jbrd_xmp").reconstruction
		#expect(xmp.appData.map(\.first) == [0xE0, 0xE1])
		#expect(
			xmp.appData[1].dropFirst(3).starts(
				with: Array("http://ns.adobe.com/xap/1.0/\0".utf8)))

		// Every APPn segment of a camera file is kept, in marker order, with the
		// length bytes naming its extent.
		// The APP2 and APPE segments take their own readers.
		var seenMarkers: Set<UInt8> = []
		for name in ["hopper_420_restart", "p3_desc3300_profile_420", "rgb_p3_profile"] {
			let camera = try Self.parse(name).reconstruction
			let appMarkers = camera.markerOrder.filter { (0xE0...0xEF).contains($0) }
			#expect(appMarkers.count > 1)
			#expect(camera.appData.map(\.first) == appMarkers)
			for app in camera.appData {
				#expect(app.count == 1 + (Int(app[1]) << 8 | Int(app[2])))
			}
			seenMarkers.formUnion(appMarkers)
		}
		#expect(seenMarkers.isSuperset(of: [0xE2, 0xEE]))
	}

	@Test("DQT definitions keep file order, precision, slot, values and segment end")
	func quantDefinitionsKeepWireFacts() throws {
		let plain = try Self.parse("small_444")
		let definitions = plain.reconstruction.quantDefinitions
		#expect(definitions.map(\.slot) == [0, 1])
		#expect(definitions.map(\.precision) == [0, 0])
		#expect(definitions.map(\.isLast) == [true, true])
		#expect(definitions.map(\.values) == Array(plain.quantTables.prefix(2)))

		// Two tables in one segment: only the second ends it.
		var merged = try JPEGParserTests.fixture("small_444")
		let first = try #require(JPEGParserTests.segmentOffset(merged, marker: 0xDB)) - 2
		let second = first + 2 + 67
		let tableBytes = Array(merged[(second + 4)..<(second + 67 + 2)])
		merged.removeSubrange(second..<(second + 2 + 67))
		merged.replaceSubrange((first + 2)..<(first + 4), with: [0x00, 0x84])
		merged.insert(contentsOf: tableBytes, at: first + 4 + 65)
		let mergedImage = try JPEGParser.parse(merged)
		#expect(mergedImage.reconstruction.quantDefinitions.map(\.isLast) == [false, true])
		#expect(
			mergedImage.reconstruction.quantDefinitions
				== definitions.enumerated().map {
					var d = $0.element
					d.isLast = $0.offset == 1
					return d
				})

		// A 16-bit table in a slot no component uses.
		var wide = try JPEGParserTests.fixture("small_444")
		let sos = try #require(JPEGParserTests.markerOffsets(0xDA, in: wide).first)
		let table: [UInt8] =
			[0xFF, 0xDB, 0x00, 0x83, 0x12]
		var payload = table
		for _ in 0..<64 { payload += [0x01, 0x2C] }
		wide.insert(contentsOf: payload, at: sos)
		let wideDefinition = try #require(
			try JPEGParser.parse(wide).reconstruction.quantDefinitions.last)
		#expect(wideDefinition.precision == 1)
		#expect(wideDefinition.slot == 2)
		#expect(wideDefinition.values == [UInt16](repeating: 300, count: 64))
		#expect(wideDefinition.isLast)
	}

	@Test("each component names the definition active when its scan began")
	func componentsNameActiveDefinition() throws {
		// One definition per slot: components follow their slot.
		let plain = try Self.parse("scan_420_111").reconstruction
		#expect(plain.componentQuantDefinitions == [0, 1, 1])

		// Slot 0 is redefined between the scans, so each component names the
		// definition its own scan saw.
		let redefined = try Self.parse("scan_420_111_dqt_redefined").reconstruction
		#expect(redefined.componentQuantDefinitions == [1, 2, 0])

		// A definition repeated unchanged stays unused, as in libjxl.
		let repeated = try Self.parse("jbrd_dqt_repeated").reconstruction
		#expect(repeated.quantDefinitions.count == 3)
		#expect(repeated.componentQuantDefinitions == [0, 2, 2])

		// Repeats of any length name the original definition.
		var repeated3 = try JPEGParserTests.fixture("small_444")
		let first = try #require(JPEGParserTests.segmentOffset(repeated3, marker: 0xDB)) - 2
		let slotZeroTable = Array(repeated3[first..<(first + 69)])
		let beforeScan = try #require(
			JPEGParserTests.markerOffsets(0xDA, in: repeated3).first)
		repeated3.insert(contentsOf: slotZeroTable + slotZeroTable, at: beforeScan)
		let walked = try JPEGParser.parse(repeated3).reconstruction
		#expect(walked.quantDefinitions.count == 4)
		#expect(walked.componentQuantDefinitions == [0, 1, 1])

		// A component no scan selects takes the definition active at EOI.
		var cut = try JPEGParserTests.fixture("scan_420_111_dqt_redefined")
		let thirdScan = JPEGParserTests.markerOffsets(0xDA, in: cut)[2]
		cut = Array(cut[..<thirdScan]) + [0xFF, 0xD9]
		let unscanned = try JPEGParser.parse(cut).reconstruction
		#expect(unscanned.componentQuantDefinitions == [1, 2, 0])
	}

	@Test(
		"DHT codes keep wire order, slot byte, counts, values and segment end, empty DHT included"
	)
	func huffmanCodesKeepWireFacts() throws {
		let plain = try Self.parse("small_444").reconstruction.huffmanCodes
		#expect(plain.count == 4)
		for code in plain {
			#expect(code.counts.count == 17)
			#expect(code.counts[0] == 0)
			#expect(code.values.last == 256)
			#expect(code.counts.reduce(0, +) == code.values.count)
			#expect(code.isLast)
		}
		#expect(Set(plain.map(\.slotID)) == [0x00, 0x01, 0x10, 0x11])

		// Lengths 2 and 3 get the sentinel at length 3.
		let small = JPEGParserTests.dhtDefinition(
			selector: 0x03, counts: [0, 1, 1], values: [0, 1])
		// A table with no symbols is one sentinel at length 1.
		let none = JPEGParserTests.dhtDefinition(selector: 0x12, counts: [], values: [])
		let source = try JPEGParserTests.fixture("small_444")
		let payload = small + none
		let both = try JPEGParser.parse(
			JPEGParserTests.withDHT(
				payload, declaredLength: payload.count + 2, in: source)
		).reconstruction.huffmanCodes
		#expect(Array(both.prefix(2)).map(\.isLast) == [false, true])
		#expect(
			both[0]
				== .init(
					slotID: 0x03,
					counts: [0, 0, 1, 2] + [Int](repeating: 0, count: 13),
					values: [0, 1, 256], isLast: false))
		#expect(
			both[1]
				== .init(
					slotID: 0x12,
					counts: [0, 1] + [Int](repeating: 0, count: 15),
					values: [256], isLast: true))

		// An empty DHT is one all-zero code, distinct from a table with no symbols.
		let empty = try Self.parse("jbrd_empty_dht").reconstruction.huffmanCodes
		#expect(
			empty.first
				== .init(
					slotID: 0, counts: [Int](repeating: 0, count: 17),
					values: [], isLast: true))
		#expect(empty.count == 5)
	}

	@Test("scans keep component positions, table selectors and Ss, Se, Ah, Al")
	func scansKeepHeaderFacts() throws {
		// Read the expected facts straight off the SOS segment.
		func expected(_ data: [UInt8]) -> [JPEGReconstructionData.Scan] {
			JPEGParserTests.markerOffsets(0xDA, in: data).map { start in
				let count = Int(data[start + 4])
				let ids = (0..<count).map { data[start + 5 + 2 * $0] }
				let frame =
					JPEGParserTests.segmentOffset(data, marker: 0xC0)! + 2 + 6
				let frameIDs = (0..<Int(data[frame - 1])).map {
					data[frame + 3 * $0]
				}
				let tail = start + 5 + 2 * count
				return .init(
					components: (0..<count).map {
						let selectors = data[start + 6 + 2 * $0]
						return .init(
							componentIndex: frameIDs.firstIndex(
								of: ids[$0])!,
							dcTable: Int(selectors >> 4),
							acTable: Int(selectors & 15))
					},
					ss: Int(data[tail]), se: Int(data[tail + 1]),
					ah: Int(data[tail + 2] >> 4), al: Int(data[tail + 2] & 15),
					extraZeroRuns: [])
			}
		}
		for name in [
			"small_444", "jbrd_ah_al", "scan_420_111", "scan_422_21", "scan_440_12",
		] {
			let data = try JPEGParserTests.fixture(name)
			#expect(
				try JPEGParser.parse(data).reconstruction.scans == expected(data),
				"\(name)")
		}
		let scans = try Self.parse("jbrd_ah_al").reconstruction.scans
		#expect(scans.map(\.ah) == [1])
		#expect(scans.map(\.al) == [2])
		#expect(scans[0].se == 63)
		// Al keeps its four bits, as libjxl does.
		let approximated = try JPEGParser.parse(
			Self.baselineJPEG(blocks: ["000000"], approximation: 0x3A))
		#expect(approximated.reconstruction.scans.map(\.ah) == [3])
		#expect(approximated.reconstruction.scans.map(\.al) == [10])
		// DC and AC selectors stay distinct.
		let selected = try JPEGParser.parse(
			Self.baselineJPEG(blocks: ["000000"], selector: 0x12))
		#expect(
			selected.reconstruction.scans[0].components == [
				.init(componentIndex: 0, dcTable: 1, acTable: 2)
			])
		#expect(
			try Self.parse("scan_420_111").reconstruction.scans.map {
				$0.components.map(\.componentIndex)
			} == [[2], [0], [1]])
	}

	@Test("blocks ending in ZRL symbols record their count at their coding position")
	func extraZeroRunsCountTrailingZRLs() throws {
		#expect(
			try Self.parse("jbrd_zero_pad_zrl").reconstruction.scans.map(
				\.extraZeroRuns)
				== [
					[
						.init(blockIndex: 0, count: 2),
						.init(blockIndex: 1, count: 1),
					]
				])
		#expect(
			try Self.parse("small_444").reconstruction.scans.allSatisfy {
				$0.extraZeroRuns.isEmpty
			})

		// DC 000; AC 0x01 = 001, ZRL = 010, EOB = 000.
		let plain = Self.bits("000", "000")
		let oneThenEOB = Self.bits("000", "010", "000")
		let resetByCoefficient = Self.bits("000", "010", "001", "1", "000")
		// Four ZRLs after a coefficient run the block past k = 63 with no EOB.
		let pastTheEnd = Self.bits("000", "001", "1", String(repeating: "010", count: 4))
		let image = try JPEGParser.parse(
			Self.baselineJPEG(blocks: [
				plain, oneThenEOB, resetByCoefficient, pastTheEnd,
			]))
		// Blocks are numbered across restarts, and in coding order within an MCU.
		for interval in [1, 2] {
			let restarted = try JPEGParser.parse(
				Self.baselineJPEG(
					blocks: [plain, plain, oneThenEOB],
					restartInterval: interval))
			#expect(
				restarted.reconstruction.scans[0].extraZeroRuns == [
					.init(blockIndex: 2, count: 1)
				])
		}
		let interleaved = try JPEGParser.parse(
			Self.baselineJPEG(
				blocks: [plain, plain, plain, plain, oneThenEOB, plain],
				components: 3))
		#expect(
			interleaved.reconstruction.scans[0].extraZeroRuns == [
				.init(blockIndex: 4, count: 1)
			])
		#expect(
			image.reconstruction.scans[0].extraZeroRuns == [
				.init(blockIndex: 1, count: 1), .init(blockIndex: 3, count: 4),
			])
	}

	@Test("sequential scans refuse EOB runs, AC categories of 12 bits and DC outside Int16")
	func sequentialScansRefuseUnreconstructableSymbols() throws {
		// DC codes 000, 001, 010, 011 for categories 0, 4, 5, 11; AC codes 000...101
		// for EOB, 0x01, ZRL, EOB1 (0x10), size 12 and size 11.
		let eob = "000"
		let emptyBlock = Self.bits("000", eob)
		let parse = { (blocks: [String]) throws in
			_ = try JPEGParser.parse(Self.baselineJPEG(blocks: blocks))
		}
		try parse([emptyBlock])
		try parse([Self.bits("000", "001", "1", eob), Self.bits("000", "010", "010", eob)])
		try parse([Self.bits("000", "101", "10101010101", eob)])

		#expect(throws: JPEGParseError.invalidCoefficientRun) {
			try parse([Self.bits("000", "011")])
		}
		#expect(throws: JPEGParseError.invalidCoefficientRun) {
			try parse([Self.bits("000", "110")])
		}
		#expect(throws: JPEGParseError.acCoefficientOutOfRange) {
			try parse([Self.bits("000", "100", "101010101010")])
		}

		// Sixteen steps of +2047 reach 32752: +15 fits Int16 and +16 does not.
		let up = (0..<16).map { _ in Self.bits("011", "11111111111", eob) }
		try parse(up + [Self.bits("001", "1111", eob)])
		#expect(throws: JPEGParseError.dcCoefficientOutOfRange) {
			try parse(up + [Self.bits("010", "10000", eob)])
		}
		// Sixteen steps of -2047 reach -32752: -16 fits and -17 does not.
		let down = (0..<16).map { _ in Self.bits("011", "00000000000", eob) }
		try parse(down + [Self.bits("010", "01111", eob)])
		#expect(throws: JPEGParseError.dcCoefficientOutOfRange) {
			try parse(down + [Self.bits("010", "01110", eob)])
		}
	}

	/// An 8-pixel-wide baseline JPEG of 1x1-sampled components, one scan, with
	/// one 8x8 block per entry of `blocks` in coding order, each given as the
	/// bits of its entropy-coded data. `restartInterval` counts MCUs, and every
	/// byte-alignment pad group is filled with `pad`.
	static func bits(_ parts: String...) -> String { parts.joined() }

	static func baselineJPEG(
		blocks: [String], components: Int = 1, selector: UInt8 = 0x00,
		approximation: UInt8 = 0, restartInterval: Int = 0, pad: Character = "1"
	) -> [UInt8] {
		func segment(_ marker: UInt8, _ payload: [UInt8]) -> [UInt8] {
			[0xFF, marker] + [
				UInt8((payload.count + 2) >> 8), UInt8((payload.count + 2) & 0xFF),
			]
				+ payload
		}
		func bytes(_ group: String) -> [UInt8] {
			var bits = group
			while !bits.count.isMultiple(of: 8) { bits.append(pad) }
			var out: [UInt8] = []
			for start in stride(from: 0, to: bits.count, by: 8) {
				let begin = bits.index(bits.startIndex, offsetBy: start)
				let byte = UInt8(
					bits[begin..<bits.index(begin, offsetBy: 8)], radix: 2)!
				out.append(byte)
				if byte == 0xFF { out.append(0) }
			}
			return out
		}
		let perGroup = restartInterval > 0 ? restartInterval * components : blocks.count
		var entropy: [UInt8] = []
		for (n, start) in stride(from: 0, to: blocks.count, by: perGroup).enumerated() {
			if n > 0 { entropy += [0xFF, 0xD0 + UInt8((n - 1) % 8)] }
			entropy += bytes(
				blocks[start..<min(start + perGroup, blocks.count)].joined())
		}
		let height = 8 * (blocks.count / components)
		let counts2: [UInt8] = [0, 0, 4] + [UInt8](repeating: 0, count: 13)
		let counts3: [UInt8] = [0, 0, 7] + [UInt8](repeating: 0, count: 13)
		let ids: [UInt8] = (1...components).map { UInt8($0) }
		let quantValues = [UInt8](repeating: 1, count: 64)
		var frame: [UInt8] = [8, UInt8(height >> 8), UInt8(height & 0xFF), 0, 8]
		frame.append(UInt8(components))
		for id in ids { frame += [id, 0x11, 0] }
		var dcTable: [UInt8] = [selector >> 4]
		dcTable += counts2
		dcTable += [0, 4, 5, 11]
		var acTable: [UInt8] = [0x10 | selector & 15]
		acTable += counts3
		acTable += [0x00, 0x01, 0xF0, 0x10, 0x0C, 0x0B, 0xE0]
		var scan: [UInt8] = [UInt8(components)]
		for id in ids { scan += [id, selector] }
		scan += [0, 63, approximation]
		var out: [UInt8] = [0xFF, 0xD8]
		out += segment(0xDB, [0] + quantValues)
		out += segment(0xC0, frame)
		out += segment(0xC4, dcTable)
		out += segment(0xC4, acTable)
		if restartInterval > 0 {
			out += segment(
				0xDD, [UInt8(restartInterval >> 8), UInt8(restartInterval & 0xFF)])
		}
		out += segment(0xDA, scan)
		out += entropy
		out += [0xFF, 0xD9]
		return out
	}

	@Test("pad bits accumulate across restarts and scans in coding order")
	func paddingBitsAccumulateAcrossRestartsAndScans() throws {
		// Four pad bits at the restart and two at the end of the scan.
		#expect(
			try Self.parse("jbrd_zero_pad_zrl").reconstruction.paddingBits
				== [Bool](repeating: false, count: 6))
		// Each group pads to its own byte: 6 bits leave 2, 9 bits leave 7, 15 leave 1.
		let short = "000000"
		let long = Self.bits("000", "010", "000")
		for (blocks, interval, expected) in [
			([short, long, short], 1, 2 + 7 + 2),
			([short, long, short], 2, 1 + 2),
			([long, short], 0, 1),
		] {
			let padded = try JPEGParser.parse(
				Self.baselineJPEG(
					blocks: blocks, restartInterval: interval, pad: "0"))
			#expect(
				padded.reconstruction.paddingBits
					== [Bool](repeating: false, count: expected))
		}
		let sample = try Self.parse("small_444").reconstruction.paddingBits
		#expect(sample.count < 8)
		#expect(sample.allSatisfy { $0 })

		// Clearing a scan's last pad bit moves one `false` to that scan's place in
		// the run, so later scans land later.
		let original = try Self.parse("scan_420_111").reconstruction.paddingBits
		let source = try JPEGParserTests.fixture("scan_420_111")
		let scanStarts = JPEGParserTests.markerOffsets(0xDA, in: source)
		var positions: [Int] = []
		for lastByte in [scanStarts[1] - 1, scanStarts[2] - 1, source.count - 3]
		where source[lastByte] & 1 == 1 {
			var edited = source
			edited[lastByte] &= 0xFE
			let bits = try JPEGParser.parse(edited).reconstruction.paddingBits
			let changed = bits.indices.filter { bits[$0] != original[$0] }
			#expect(bits.count == original.count)
			#expect(changed.count == 1)
			positions += changed
		}
		#expect(positions.count >= 2)
		#expect(positions == positions.sorted() && Set(positions).count == positions.count)

		// libjpeg-turbo pads with ones: the groups of three scans, each cut by
		// restarts, are all ones and come in one run.
		for (name, groups) in [("scan_420_111_restart", 3), ("hopper_420_restart", 1)] {
			let data = try JPEGParserTests.fixture(name)
			let restarts = (0xD0...0xD7).reduce(0) {
				$0 + JPEGParserTests.markerOffsets(UInt8($1), in: data).count
			}
			let bits = try Self.parse(name).reconstruction.paddingBits
			#expect(bits.allSatisfy { $0 }, "\(name)")
			#expect(bits.count <= 7 * (restarts + groups), "\(name)")
			#expect(bits.count >= restarts + groups - 1, "\(name)")
		}
	}
}

/// APP typing follows libjxl `DetectIccProfile` and `DetectBlobs`.
@Suite("JPEG reconstruction APP typing")
struct JPEGReconstructionTypingTests {
	static func app(_ marker: UInt8, _ payload: [UInt8]) -> [UInt8] {
		[marker, UInt8((payload.count + 2) >> 8), UInt8((payload.count + 2) & 0xFF)]
			+ payload
	}

	static func icc(_ chunk: UInt8, of count: UInt8) -> [UInt8] {
		app(0xE2, Array("ICC_PROFILE\0".utf8) + [chunk, count, 0x55])
	}

	@Test(
		"canonical ICC_PROFILE chunks are typed ICC")
	func canonicalICCChunksAreTyped() throws {
		typealias Kind = JPEGReconstruction.AppMarkerType
		let chunked = try JPEGReconstructionRetentionTests.parse("p3_desc3300_profile_420")
		let types = try JPEGReconstruction.appMarkerTypes(chunked.reconstruction.appData)
		let markers = chunked.reconstruction.appData.map(\.first)
		#expect(markers == [0xE0, 0xE2, 0xE2])
		#expect(types == [.unknown, .icc, .icc])
		let rgb = try JPEGReconstructionRetentionTests.parse("rgb_p3_profile")
		let rgbTypes = try JPEGReconstruction.appMarkerTypes(rgb.reconstruction.appData)
		#expect(
			zip(rgb.reconstruction.appData, rgbTypes).filter { $0.1 == .icc }.map {
				$0.0[0]
			} == [0xE2])
		#expect(!rgbTypes.contains(.exif) && !rgbTypes.contains(.xmp))

		// A second complete set repeats chunk 1 and stays untyped.
		let twice = [Self.icc(1, of: 1), Self.icc(1, of: 1)]
		#expect(try JPEGReconstruction.appMarkerTypes(twice) == [.icc, .unknown])
		// Too short for the tag, a different tag, or another marker: untyped.
		let others: [[UInt8]] = [
			Self.app(0xE2, Array("ICC_PROFILE\0".utf8)),
			Self.app(0xE2, Array("ICC_PROFILF\0".utf8) + [1, 1]),
			Self.app(0xE3, Array("ICC_PROFILE\0".utf8) + [1, 1]),
			Self.app(0xE2, Array("ICC_PROFILEX".utf8) + [1, 1, 5]),
		]
		#expect(
			try JPEGReconstruction.appMarkerTypes(others) == [
				.unknown, .unknown, .unknown, .unknown,
			])
	}

	@Test(
		"ICC chunks not numbered 1...n under one count throw")
	func irregularICCChunksThrow() throws {
		let irregular: [[[UInt8]]] = [
			[Self.icc(1, of: 2)],
			[Self.icc(1, of: 2), Self.icc(2, of: 3)],
			[Self.icc(1, of: 0)],
			[Self.icc(1, of: 3), Self.icc(2, of: 3)],
		]
		for appData in irregular {
			#expect(throws: JPEGReconstructionError.irregularICCChunks) {
				try JPEGReconstruction.appMarkerTypes(appData)
			}
		}
		// A chunk out of order never starts a set, so nothing is typed or owed.
		#expect(try JPEGReconstruction.appMarkerTypes([Self.icc(2, of: 2)]) == [.unknown])
		#expect(
			try JPEGReconstruction.appMarkerTypes([
				Self.icc(1, of: 2), Self.icc(2, of: 2),
			])
				== [.icc, .icc])
		// A declared count of 0 is replaced by the next typed chunk's.
		#expect(
			try JPEGReconstruction.appMarkerTypes([
				Self.icc(1, of: 0), Self.icc(2, of: 2),
			])
				== [.icc, .icc])
	}

	@Test(
		"only the first Exif and first XMP APP1 are typed; a bare Exif tag stays untyped, a bare XMP tag is typed"
	)
	func firstExifAndXMPAreTyped() throws {
		let exif = Array("Exif\0\0".utf8)
		let xmp = Array("http://ns.adobe.com/xap/1.0/\0".utf8)
		let appData = [
			Self.app(0xE1, exif),
			Self.app(0xE1, exif + [1]),
			Self.app(0xE1, exif + [2]),
			Self.app(0xE1, xmp),
			Self.app(0xE1, xmp + [1]),
			Self.app(0xE1, Array("Exif\0".utf8) + [1, 2]),
			Self.app(0xE0, exif + [1]),
		]
		#expect(
			try JPEGReconstruction.appMarkerTypes(appData)
				== [
					.unknown, .exif, .unknown, .xmp, .unknown, .unknown,
					.unknown,
				])
		// The tag's terminating NUL is part of it.
		#expect(
			try JPEGReconstruction.appMarkerTypes([
				Self.app(0xE1, Array(xmp.dropLast()) + [0x31])
			])
				== [.unknown])
		let camera = try JPEGReconstructionRetentionTests.parse("hopper_420_restart")
		let types = try JPEGReconstruction.appMarkerTypes(camera.reconstruction.appData)
		#expect(types.filter { $0 == .exif }.count == 1)
	}

	/// `DetectBlobs` types the bare tag (enc_jpeg_data.cc:112-116), but
	/// `SetBlobsFromJpegData` fills the xml box from the first XMP APP1 with a
	/// payload (:374-408), so cjxl -e 4 -j 1 writes ftyp, jxlp, jbrd,
	/// brob(xml, 12 B), jxlp.
	@Test("a bare XMP tag keeps the type, and the next XMP fills the xml box")
	func bareXMPBeforeXMPFillsXMLBox() throws {
		let source = try JXLContainerTests.jpeg(withAPP1: [
			JXLContainerTests.xmpTag,
			JXLContainerTests.xmpTag + JXLContainerTests.xmpPayload,
		])
		let image = try JPEGParser.parse(source)
		#expect(
			try JPEGReconstruction.appMarkerTypes(image.reconstruction.appData)
				== [.xmp, .unknown, .unknown])
		let reconstruction = try JPEGReconstruction(JPEGTranscode(image))
		#expect(reconstruction.xmp == JXLContainerTests.xmpPayload)
		let boxes = try #require(JXLContainerTests.container(reconstruction))
		#expect(boxes.map(\.type) == ["ftyp", "jxlp", "jbrd", "brob", "jxlp"])
		#expect(boxes[3].contents.prefix(4) == Array("xml ".utf8)[...])
		#expect(
			JXLContainerTests.brotliStream(boxes[3])
				== BrotliEncoder.compress(JXLContainerTests.xmpPayload))
	}
}

@Suite("JPEGData fields")
struct JPEGDataFieldsTests {
	typealias HuffmanCode = JPEGReconstructionData.HuffmanCode

	@Test("each unexpressible input throws its error")
	func unexpressibleInputThrows() throws {
		let base = try JPEGParser.parse(JPEGParserTests.fixture("small_444"))
		func fields(_ edit: (inout JPEGReconstructionData) -> Void) throws {
			var image = base
			edit(&image.reconstruction)
			_ = try JPEGReconstruction.fields(
				image,
				types: [JPEGReconstruction.AppMarkerType](
					repeating: .unknown,
					count: image.reconstruction.appData.count))
		}
		try fields { _ in }

		try fields { $0.markerOrder = [UInt8](repeating: 0xE0, count: 16384) }
		#expect(throws: JPEGReconstructionError.tooManyMarkers(count: 16385)) {
			try fields { $0.markerOrder = [UInt8](repeating: 0xE0, count: 16385) }
		}

		let definition = base.reconstruction.quantDefinitions[0]
		#expect(throws: JPEGReconstructionError.quantDefinitionCount(0)) {
			try fields { $0.quantDefinitions = [] }
		}
		#expect(throws: JPEGReconstructionError.quantDefinitionCount(4)) {
			try fields {
				$0.quantDefinitions = [
					definition, definition, definition, definition,
				]
			}
		}

		// The unused definition must copy its predecessor; the first cannot be unused.
		var other = definition
		other.values[5] += 1
		try fields {
			$0.quantDefinitions = [definition, definition, other]
			$0.componentQuantDefinitions = [0, 2, 2]
		}
		try fields {
			$0.quantDefinitions = [definition, other, other]
			$0.componentQuantDefinitions = [0, 1, 1]
		}
		#expect(throws: JPEGReconstructionError.unusedQuantDefinition(position: 1)) {
			try fields {
				$0.quantDefinitions = [definition, other, other]
				$0.componentQuantDefinitions = [0, 2, 2]
			}
		}
		#expect(throws: JPEGReconstructionError.unusedQuantDefinition(position: 0)) {
			try fields { $0.componentQuantDefinitions = [1, 1, 1] }
		}

		let code = base.reconstruction.huffmanCodes[0]
		try fields { $0.huffmanCodes = [code, code] }
		try fields { $0.huffmanCodes = [HuffmanCode](repeating: code, count: 89) }
		#expect(throws: JPEGReconstructionError.huffmanCodeCount(1)) {
			try fields { $0.huffmanCodes = [code] }
		}
		#expect(throws: JPEGReconstructionError.huffmanCodeCount(90)) {
			try fields { $0.huffmanCodes = [HuffmanCode](repeating: code, count: 90) }
		}
		// 255 codes at the longest length, with the sentinel, overflow the count.
		var heavy = code
		heavy.counts = [Int](repeating: 0, count: 17)
		heavy.counts[16] = 255
		heavy.values = Array(0..<254) + [256]
		try fields { $0.huffmanCodes = [code, heavy] }
		heavy.counts[16] = 256
		heavy.values = Array(0..<255) + [256]
		#expect(throws: JPEGReconstructionError.huffmanCountOverflow(code: 1)) {
			try fields { $0.huffmanCodes = [code, heavy] }
		}

		let runs = { (count: Int) in
			(0..<count).map {
				JPEGReconstructionData.ExtraZeroRun(blockIndex: $0, count: 1)
			}
		}
		try fields { $0.scans[0].extraZeroRuns = runs(65555) }
		var multiScan = try JPEGParser.parse(JPEGParserTests.fixture("scan_420_111"))
		multiScan.reconstruction.scans[2].extraZeroRuns = runs(65556)
		#expect(throws: JPEGReconstructionError.tooManyExtraZeroRuns(scan: 2, count: 65556))
		{
			try JPEGReconstruction.fields(multiScan, types: [.unknown])
		}

		try fields { $0.interMarkerData = [[UInt8](repeating: 0, count: 65535)] }
		#expect(throws: JPEGReconstructionError.interMarkerDataTooLong(65536)) {
			try fields { $0.interMarkerData = [[UInt8](repeating: 0, count: 65536)] }
		}

		try fields { $0.tailData = [UInt8](repeating: 0, count: 4_260_096) }
		#expect(throws: JPEGReconstructionError.tailDataTooLong(4_260_097)) {
			try fields { $0.tailData = [UInt8](repeating: 0, count: 4_260_097) }
		}

		var padding = [Bool](repeating: true, count: (1 << 24) - 1)
		padding[0] = false
		try fields { $0.paddingBits = padding }
		padding.append(false)
		#expect(throws: JPEGReconstructionError.tooManyPaddingBits(1 << 24)) {
			try fields { $0.paddingBits = padding }
		}
	}

	@Test("a file libjxl accepts through its first-definition binding throws here")
	func quantRebindingBeyondLibjxlThrows() throws {
		// Slot 0 is redefined with slot 1's table: libjxl binds component 0 to the
		// first definition and accepts the unused repeat, T.81 binds the repeat.
		var data = try JPEGParserTests.fixture("small_444")
		let first = try #require(JPEGParserTests.segmentOffset(data, marker: 0xDB)) - 2
		var slotOneAsZero = Array(data[(first + 69)..<(first + 138)])
		slotOneAsZero[4] = 0
		let beforeScan = try #require(JPEGParserTests.markerOffsets(0xDA, in: data).first)
		data.insert(contentsOf: slotOneAsZero, at: beforeScan)
		let image = try JPEGParser.parse(data)
		#expect(image.reconstruction.componentQuantDefinitions == [2, 1, 1])
		#expect(throws: JPEGReconstructionError.unusedQuantDefinition(position: 0)) {
			try JPEGReconstruction.fields(image, types: [.unknown])
		}
	}

	@Test("a component's quant_idx is the position of its bound definition")
	func quantIndexIsBoundDefinitionPosition() throws {
		let image = try JPEGParser.parse(
			JPEGParserTests.fixture("scan_420_111_dqt_redefined"))
		let data = image.reconstruction
		#expect(data.quantDefinitions.count == 3)
		#expect(data.componentQuantDefinitions == [1, 2, 0])
		func fields(_ positions: [Int]) throws -> [UInt8] {
			var edited = image
			edited.reconstruction.componentQuantDefinitions = positions
			return try JPEGReconstruction.fields(edited, types: [.unknown])
		}
		let bound = try fields([1, 2, 0])
		#expect(try fields([2, 1, 0]) != bound)
		// Each definition here differs from its predecessor, so every one must be used.
		#expect(throws: JPEGReconstructionError.unusedQuantDefinition(position: 1)) {
			try fields([0, 0, 0])
		}
	}
}

@Suite("JPEG reconstruction")
struct JPEGReconstructionAssemblyTests {
	@Test("Brotli input is untyped APP, then COM, inter-marker and tail bytes")
	func brotliInputOrder() throws {
		var data = JPEGReconstructionData()
		data.appData = [[1], [2], [3], [8], [9]]
		data.comData = [[4]]
		data.interMarkerData = [[5], [6]]
		data.tailData = [7]
		let input = JPEGReconstruction.brotliInput(
			data, types: [.unknown, .exif, .unknown, .icc, .xmp])
		#expect(input == [1, 3, 4, 5, 6, 7])
		let tail = try JPEGParser.parse(JPEGParserTests.fixture("jbrd_tail"))
		let types = try JPEGReconstruction.appMarkerTypes(tail.reconstruction.appData)
		#expect(
			JPEGReconstruction.brotliInput(tail.reconstruction, types: types)
				== tail.reconstruction.appData[0] + [0xDE, 0xAD, 0xBE, 0xEF, 0x00])
	}

	@Test("Exif and XMP blobs are the typed payloads after their tags")
	func metadataBlobsFollowTags() throws {
		let camera = try JPEGParser.parse(JPEGParserTests.fixture("hopper_420_restart"))
		let reconstruction = try JPEGReconstruction(JPEGTranscode(camera))
		let app = try #require(
			camera.reconstruction.appData.first { $0.count > 9 && $0[0] == 0xE1 })
		#expect(Array(app[3..<9]) == Array("Exif\0\0".utf8))
		#expect(reconstruction.exif == Array(app[9...]))
		#expect(reconstruction.xmp == nil)

		let xmp = try JPEGParser.parse(JPEGParserTests.fixture("jbrd_xmp"))
		let tagged = try JPEGReconstruction(JPEGTranscode(xmp))
		#expect(tagged.xmp == Array("<x:xmpmeta xmlns:x='adobe:ns:meta/'/>".utf8))
		#expect(tagged.exif == nil)

		// A bare XMP tag is typed, but leaves no blob for the xml box.
		var bare = try JPEGParser.parse(JPEGParserTests.fixture("small_444"))
		bare.reconstruction.appData.append(
			[0xE1, 0, 31] + Array("http://ns.adobe.com/xap/1.0/\0".utf8))
		#expect(try JPEGReconstruction(JPEGTranscode(bare)).xmp == nil)
	}

	@Test("an ICC-typed APP2 with no coded profile throws")
	func typedICCNeedsCodedProfile() throws {
		var image = try JPEGParser.parse(JPEGParserTests.fixture("p3_desc3300_profile_420"))
		_ = try JPEGReconstruction(JPEGTranscode(image))
		image.iccProfile = nil
		#expect(throws: JPEGReconstructionError.uncodedICC) {
			try JPEGReconstruction(JPEGTranscode(image))
		}
		// Without ICC chunks there is nothing to code.
		_ = try JPEGReconstruction(
			JPEGTranscode(JPEGParser.parse(JPEGParserTests.fixture("small_444"))))
	}
}

#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	/// The jbrd tail is a Brotli stream a reference decoder inflates to exactly
	/// the bytes `brotliInput` names.
	@Suite("JPEG reconstruction Brotli tail")
	struct JPEGReconstructionBrotliTests {
		@Test(
			"the stream after the fields inflates to the untyped bytes",
			.enabled(if: ExternalDecoder.binary(variable: "BROTLI_REFERENCE") != nil))
		func tailInflatesToBrotliInput() throws {
			let binary = try #require(
				ExternalDecoder.binary(variable: "BROTLI_REFERENCE"))
			for name in [
				"jbrd_com", "jbrd_tail", "jbrd_fill", "hopper_420_restart",
				"p3_desc3300_profile_420",
				"small_444",
			] {
				let image = try JPEGParser.parse(JPEGParserTests.fixture(name))
				let reconstruction = try JPEGReconstruction(JPEGTranscode(image))
				let types = try JPEGReconstruction.appMarkerTypes(
					image.reconstruction.appData)
				let fields = try JPEGReconstruction.fields(image, types: types)
				#expect(reconstruction.jbrd.starts(with: fields))
				let inflated = try ExternalDecoder.referenceDecode(
					Array(reconstruction.jbrd.dropFirst(fields.count)),
					binary: binary)
				#expect(
					inflated
						== JPEGReconstruction.brotliInput(
							image.reconstruction, types: types),
					"\(name)")
			}
		}
	}
#endif
