import Testing

@testable import JXLEncoder

/// The entropy-coding choices libjxl a7a9c787 makes at `-e 4` (kCheetah) for
/// both the pixel path and `-j 1`, pinned against the source lines that make
/// them.
@Suite("Entropy coding follows libjxl e4 configuration")
struct EntropyE4ConfigurationTests {
	private static func serializedANSLogAlphaSize(_ code: EntropyCode) -> Int {
		#expect(code.lz77 == nil)
		var contextMap = BitWriter()
		EntropyCodeWriter.writeContextMap(code, writer: &contextMap)
		// LZ77 disabled bit (1) + context map, then use_prefix_code (1) and
		// log_alpha_size - 5 (2) (enc_ans.cc:973-979).
		let offset = 1 + contextMap.bitsWritten

		var full = BitWriter()
		EntropyCodeWriter.write(code, writer: &full)
		let bytes = full.bytes
		func bit(_ index: Int) -> Int {
			Int((bytes[index / 8] >> (index % 8)) & 1)
		}
		#expect(bit(0) == 0)
		#expect(bit(offset) == 0)
		return (bit(offset + 1) | (bit(offset + 2) << 1)) + 5
	}

	@Test(
		"a one-shot frame's ANS-coded AC code signals log_alpha_size 7 (enc_ans.cc:725)")
	func oneShotACCodeUsesLogAlphaSeven() throws {
		let image = try ConcurrentEncodeTests.image(width: 64, height: 64)
		let pixel = try SwiftSemanticEncoding.encode(image, distance: 1)
		#expect(try Encoder.encode(image, distance: 1) == pixel.codestream)
		#expect(pixel.decisions.dcCode != nil)
		let pixelAC = pixel.decisions.acCode
		#expect(pixelAC.ansInfoTables != nil)
		#expect(pixelAC.logAlphabetSize == 7)
		let pixelSerialized = Self.serializedANSLogAlphaSize(pixelAC)
		#expect(pixelSerialized == 7)

		let jpeg = try JPEGTranscode(
			JPEGParser.parse(JPEGParserTests.fixture("small_444")))
		var jpegWriter = BitWriter()
		let jpegAC = try Encoder.encodeJPEGFrame(
			jpeg, loopFilter: .init(gaborish: false, epfIterations: 0),
			writer: &jpegWriter
		).ac
		#expect(jpegAC.ansInfoTables != nil)
		#expect(jpegAC.logAlphabetSize == 7)
		let jpegSerialized = Self.serializedANSLogAlphaSize(jpegAC)
		#expect(jpegSerialized == 7)
	}

	@Test(
		"a streaming frame's ANS-coded AC code signals log_alpha_size 8 (enc_ans.cc:719-721)"
	)
	func streamingACCodeUsesLogAlphaEight() throws {
		let image = try ConcurrentEncodeTests.image(width: 2049, height: 16)
		#expect(ImageDim(width: 2049, height: 16).groupCount == 9)
		let streaming = try SwiftSemanticEncoding.encode(image, distance: 1)
		#expect(try Encoder.encode(image, distance: 1) == streaming.codestream)
		#expect(streaming.decisions.dcCode == nil)
		let acCode = streaming.decisions.acCode
		#expect(acCode.ansInfoTables != nil)
		#expect(acCode.logAlphabetSize == 8)
		let serialized = Self.serializedANSLogAlphaSize(acCode)
		#expect(serialized == 8)
	}

	private static func fourLaneBitCost(
		_ counts: [UInt32],
		reduce: (SIMD4<Float>) -> Float = { ($0[0] + $0[1]) + ($0[2] + $0[3]) }
	) -> Float {
		let totalCount = counts.reduce(0) { $0 + Int($1) }
		guard totalCount != 0 else { return 0 }
		let total = Float(totalCount)
		let inverseTotal = 1.0 / total
		var lanes = SIMD4<Float>(repeating: 0)
		for (i, count) in counts.enumerated() {
			let value = Float(count)
			if count == 0 || value == total { continue }
			lanes[i & 3] += -(value * FastMath.log2(inverseTotal * value))
		}
		return reduce(lanes)
	}

	private static func serialBitCost(_ counts: [UInt32]) -> Float {
		let totalCount = counts.reduce(0) { $0 + Int($1) }
		guard totalCount != 0 else { return 0 }
		let total = Float(totalCount)
		let inverseTotal = 1.0 / total
		var cost: Float = 0
		for count in counts {
			let value = Float(count)
			if count == 0 || value == total { continue }
			cost += -(value * FastMath.log2(inverseTotal * value))
		}
		return cost
	}

	private static let reductionCounts: [UInt32] = [
		511_835, 609_709, 128_043, 579_356, 793_822, 787_856, 59_456, 194_498,
		128_268, 702_709, 329_019, 477_493, 50_554, 964_476, 996_148, 945_260,
		905_508, 395_548, 729_126, 527_050, 315_437, 574_725, 845_840, 828_396,
		394_900, 217_088, 851_621, 202_291, 346_378, 657_774, 160_264, 614_604,
	]

	private static func histogram(from counts: [UInt32]) -> Histogram {
		var histogram = Histogram()
		histogram.counts = counts
		histogram.totalCount = counts.reduce(0) { $0 + Int($1) }
		return histogram
	}

	@Test(
		"Shannon cost adds symbol i into lane i mod 4 and reduces (l0+l1)+(l2+l3), as HistogramEntropy does on NEON (enc_cluster.cc:64-81)"
	)
	func bitCostAccumulatesInFourLanes() throws {
		var histogram = Self.histogram(from: Self.reductionCounts)
		histogram.computeBitCost()
		let expected = Self.fourLaneBitCost(Self.reductionCounts)
		let serial = Self.serialBitCost(Self.reductionCounts)
		#expect(expected.bitPattern != serial.bitPattern)
		#expect(histogram.bitCost.bitPattern == expected.bitPattern)

		// Distinguish (l0+l1)+(l2+l3) from (l0+l2)+(l1+l3): a 4-symbol histogram
		// whose four unequal lanes round differently under the two pair groupings.
		let pairOrderCounts: [UInt32] = [500_000, 2, 3, 4]
		var pairOrderHistogram = Self.histogram(from: pairOrderCounts)
		pairOrderHistogram.computeBitCost()
		let expectedPairOrder = Self.fourLaneBitCost(pairOrderCounts)
		let swappedPairOrder = Self.fourLaneBitCost(pairOrderCounts) {
			($0[0] + $0[2]) + ($0[1] + $0[3])
		}
		#expect(expectedPairOrder.bitPattern != swappedPairOrder.bitPattern)
		#expect(pairOrderHistogram.bitCost.bitPattern == expectedPairOrder.bitPattern)
	}

	@Test(
		"histogram distance is the four-lane combined cost minus both four-lane costs (enc_cluster.cc:84-103)"
	)
	func distanceUsesFourLaneCosts() throws {
		let countsA = Self.reductionCounts.map { $0 / 2 }
		let countsB = zip(Self.reductionCounts, countsA).map { $0 - $1 }
		var a = Self.histogram(from: countsA)
		var b = Self.histogram(from: countsB)
		a.computeBitCost()
		b.computeBitCost()

		let expectedA = Self.fourLaneBitCost(countsA)
		let expectedB = Self.fourLaneBitCost(countsB)
		let expectedCombined = Self.fourLaneBitCost(Self.reductionCounts)
		let expectedDistance = (expectedCombined - expectedA) - expectedB

		let serialDistance =
			(Self.serialBitCost(Self.reductionCounts) - Self.serialBitCost(countsA))
			- Self.serialBitCost(countsB)
		#expect(expectedDistance.bitPattern != serialDistance.bitPattern)
		#expect(
			HistogramCluster.distance(a, b).bitPattern == expectedDistance.bitPattern)

		// Also verify distance uses (l0+l1)+(l2+l3) rather than (l0+l2)+(l1+l3).
		let pairA: [UInt32] = [500_000, 1, 2, 3]
		let pairB: [UInt32] = [500_000, 2, 3, 4]
		let pairCombined = zip(pairA, pairB).map(+)
		var histA = Self.histogram(from: pairA)
		var histB = Self.histogram(from: pairB)
		histA.computeBitCost()
		histB.computeBitCost()
		let expectedPairDistance =
			(Self.fourLaneBitCost(pairCombined) - Self.fourLaneBitCost(pairA))
			- Self.fourLaneBitCost(pairB)
		let swappedPairDistance =
			(Self.fourLaneBitCost(pairCombined) { ($0[0] + $0[2]) + ($0[1] + $0[3]) }
				- Self.fourLaneBitCost(pairA) { ($0[0] + $0[2]) + ($0[1] + $0[3]) })
			- Self.fourLaneBitCost(pairB) { ($0[0] + $0[2]) + ($0[1] + $0[3]) }
		#expect(expectedPairDistance.bitPattern != swappedPairDistance.bitPattern)
		#expect(
			HistogramCluster.distance(histA, histB).bitPattern
				== expectedPairDistance.bitPattern)
	}

	@Test(
		"uint-config cost adds CeilLog2(split+1) + CeilLog2(split-msb+1) for the config's signaling (enc_ans.cc:863-864)"
	)
	func uintConfigCostAddsSignalingWidths() throws {
		// Single-symbol histogram has zero data bits and a small integer header
		// cost, so all Float sums below are exact.
		let counts = Self.histogram(from: [16])
		let zero = HybridUintConfiguration(splitExponent: 0, msbInToken: 0, lsbInToken: 0)
		let config420 = HybridUintConfiguration(
			splitExponent: 4, msbInToken: 2, lsbInToken: 0)
		let config412 = HybridUintConfiguration(
			splitExponent: 4, msbInToken: 1, lsbInToken: 2)
		let config201 = HybridUintConfiguration(
			splitExponent: 2, msbInToken: 0, lsbInToken: 1)
		let config440 = HybridUintConfiguration(
			splitExponent: 4, msbInToken: 4, lsbInToken: 0)

		for extraBits in [0, 13] {
			let base = SectionOptimizer.uintConfigCost(
				counts: counts, extraBits: extraBits, configuration: zero)
			let cost420 = SectionOptimizer.uintConfigCost(
				counts: counts, extraBits: extraBits, configuration: config420)
			let cost412 = SectionOptimizer.uintConfigCost(
				counts: counts, extraBits: extraBits, configuration: config412)
			let cost201 = SectionOptimizer.uintConfigCost(
				counts: counts, extraBits: extraBits, configuration: config201)
			let cost440 = SectionOptimizer.uintConfigCost(
				counts: counts, extraBits: extraBits, configuration: config440)
			#expect((cost420 - base).bitPattern == Float(5).bitPattern)
			#expect((cost412 - base).bitPattern == Float(5).bitPattern)
			#expect((cost201 - base).bitPattern == Float(4).bitPattern)
			#expect((cost440 - base).bitPattern == Float(3).bitPattern)
		}
	}

	@Test(
		"uint-config cost adds the token extra bits exactly (enc_ans.cc:861)"
	)
	func uintConfigCostAddsExtraBitsExactly() throws {
		let counts = Self.histogram(from: [16])
		let configs = [
			HybridUintConfiguration(splitExponent: 4, msbInToken: 2, lsbInToken: 0),
			HybridUintConfiguration(splitExponent: 4, msbInToken: 1, lsbInToken: 2),
			HybridUintConfiguration(splitExponent: 0, msbInToken: 0, lsbInToken: 0),
			HybridUintConfiguration(splitExponent: 2, msbInToken: 0, lsbInToken: 1),
		]
		for configuration in configs {
			let base = SectionOptimizer.uintConfigCost(
				counts: counts, extraBits: 5, configuration: configuration)
			for delta in [1, 7, 1024, 100_000] {
				let raised = SectionOptimizer.uintConfigCost(
					counts: counts, extraBits: 5 + delta,
					configuration: configuration)
				#expect((raised - base).bitPattern == Float(delta).bitPattern)
			}
		}
	}

	@Test(
		"uint-config cost carries no log_alpha_size split-field term"
	)
	func uintConfigCostOmitsSplitField() throws {
		let zero = HybridUintConfiguration(splitExponent: 0, msbInToken: 0, lsbInToken: 0)
		for rawCounts: [UInt32] in [[16], [10, 20, 5, 1]] {
			let counts = Self.histogram(from: rawCounts)
			let populationCost = ANSEncodingHistogram.computeBest(
				counts: counts.counts, strategy: .fast
			).cost
			let cost = SectionOptimizer.uintConfigCost(
				counts: counts, extraBits: 0, configuration: zero)
			#expect(cost.bitPattern == populationCost.bitPattern)
		}
	}
}
