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
		let acCode = streaming.decisions.acCode
		#expect(acCode.ansInfoTables != nil)
		#expect(acCode.logAlphabetSize == 8)
		let serialized = Self.serializedANSLogAlphaSize(acCode)
		#expect(serialized == 8)
	}

	@Test(
		"Shannon cost adds symbol i into lane i mod 4 and reduces (l0+l1)+(l2+l3), as HistogramEntropy does on NEON (enc_cluster.cc:64-81)",
		.disabled("pending implementation"))
	func bitCostAccumulatesInFourLanes() throws {}

	@Test(
		"histogram distance is the four-lane combined cost minus both four-lane costs (enc_cluster.cc:84-103)",
		.disabled("pending implementation"))
	func distanceUsesFourLaneCosts() throws {}

	@Test(
		"uint-config cost adds CeilLog2(split+1) + CeilLog2(split-msb+1) for the config's signaling (enc_ans.cc:863-864)",
		.disabled("pending implementation"))
	func uintConfigCostAddsSignalingWidths() throws {}

	@Test(
		"uint-config cost adds the token extra bits exactly (enc_ans.cc:861)",
		.disabled("pending implementation"))
	func uintConfigCostAddsExtraBitsExactly() throws {}

	@Test(
		"uint-config cost carries no log_alpha_size split-field term",
		.disabled("pending implementation"))
	func uintConfigCostOmitsSplitField() throws {}
}
