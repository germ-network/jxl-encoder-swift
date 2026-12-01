import Testing

@testable import JXLEncoder

/// The entropy coder has no fixed alphabet or placeholder code: histograms
/// grow with the symbols they see, every code's log alphabet size is chosen
/// by its builder, and a section stages its tokens until a code is built for
/// them.
@Suite("Entropy alphabet and staging contract")
struct EntropyAlphabetContractTests {
	@Test(
		"a new histogram is empty and grows to the next multiple of 8 above its largest symbol (enc_ans_params.h:122-128)"
	)
	func newHistogramIsEmpty() {
		var histogram = Histogram()
		#expect(histogram.counts.isEmpty)
		#expect(histogram.totalCount == 0)

		histogram.add(0)
		#expect(histogram.counts.count == 8)
		#expect(histogram.counts[0] == 1)
		#expect(histogram.totalCount == 1)

		histogram.add(7)
		#expect(histogram.counts.count == 8)
		#expect(histogram.counts[7] == 1)
		#expect(histogram.totalCount == 2)

		histogram.add(8)
		#expect(histogram.counts.count == 16)
		#expect(histogram.counts[8] == 1)
		#expect(histogram.totalCount == 3)

		histogram.add(20)
		#expect(histogram.counts.count == 24)
		#expect(histogram.counts[20] == 1)
		#expect(histogram.totalCount == 4)
	}

	@Test(
		"a code from the public initializer is prefix-coded and records PREFIX_MAX_BITS (enc_ans.cc:717-718)"
	)
	func publicInitializerBuildsPrefixCode() {
		let prefixCode = PrefixCode(depths: [1, 1], bits: [0, 1])
		let code = EntropyCode(contextMap: [0], prefixCodes: [prefixCode])
		#expect(code.ansInfoTables == nil)
		#expect(code.logAlphabetSize == PrefixCodeWriter.prefixMaxBits)
		#expect(code.logAlphabetSize == 15)
	}

	@Test(
		"a new section emits no bits for staged tokens until it is flushed",
		.disabled("not yet implemented"))
	func newSectionStagesUntilFlushed() {}

	@Test(
		"flushing through a prefix code emits each token's prefix bits with its extra bits above them, in order",
		.disabled("not yet implemented"))
	func flushThroughPrefixCodeWritesEachToken() {}

	@Test(
		"a prewritten section finishes with exactly the bits it was given",
		.disabled("not yet implemented"))
	func prewrittenSectionFinishesWithItsBits() {}
}
