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

	@Test("a new section emits no bits for staged tokens until it is flushed")
	func newSectionStagesUntilFlushed() {
		var section = SectionWriter()
		section.write(token: Token(context: 0, value: 0))
		section.write(token: Token(context: 0, value: 1))
		#expect(section.bitsWritten == 0)
		#expect(section.finished().bitsWritten == 0)
		#expect(
			section.staged == [
				Token(context: 0, value: 0),
				Token(context: 0, value: 1),
			])

		let code = EntropyCode(
			contextMap: [0],
			prefixCodes: [PrefixCode(depths: [1, 1], bits: [0, 1])])
		section.flush(code: code)
		#expect(section.staged.isEmpty)
		#expect(section.bitsWritten == 2)
	}

	@Test(
		"flushing through a prefix code emits each token's prefix bits with its extra bits above them, in order"
	)
	func flushThroughPrefixCodeWritesEachToken() {
		var depths0 = [UInt8](repeating: 0, count: 17)
		var bits0 = [UInt16](repeating: 0, count: 17)
		depths0[0] = 1
		bits0[0] = 0
		depths0[16] = 1
		bits0[16] = 1

		var depths1 = [UInt8](repeating: 0, count: 21)
		var bits1 = [UInt16](repeating: 0, count: 21)
		depths1[0] = 1
		bits1[0] = 0
		depths1[2] = 2
		bits1[2] = 0b01
		depths1[20] = 2
		bits1[20] = 0b11

		let code = EntropyCode(
			contextMap: [1, 0, 1],
			prefixCodes: [
				PrefixCode(depths: depths0, bits: bits0),
				PrefixCode(depths: depths1, bits: bits1),
			])

		var section = SectionWriter(contextOffset: 1)
		section.write(token: Token(context: 0, value: 17))
		section.write(token: Token(context: 1, value: 2))
		section.write(token: Token(context: 1, value: 37))
		section.flush(code: code)

		var finished = section.finished()
		#expect(finished.bitsWritten == 10)
		finished.zeroPadToByte()
		#expect(finished.take() == [0xEB, 0x02])
	}

	@Test("a prewritten section finishes with exactly the bits it was given")
	func prewrittenSectionFinishesWithItsBits() {
		var prewritten = BitWriter()
		prewritten.write(5, 0b10110)
		prewritten.write(8, 0xA5)
		let section = SectionWriter(prewritten: prewritten)
		#expect(section.bitsWritten == 13)
		#expect(section.staged.isEmpty)

		var finished = section.finished()
		#expect(finished.bitsWritten == 13)
		#expect(finished.bytes == [0xB6, 0x14])
		finished.zeroPadToByte()
		#expect(finished.take() == [0xB6, 0x14])
	}
}
