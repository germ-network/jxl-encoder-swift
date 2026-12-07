import Testing

@testable import JXLEncoder

/// Every token path encodes with the code's selected hybrid-uint
/// configurations, falling back to (4, 2, 0) only when none were selected.
@Suite("token writers honour the code's uint configurations")
struct UintConfigurationRoutingTests {
	/// One configuration per histogram; context `h` selects histogram `h`.
	/// For every value in `tokens` each of these, and the fallback, produces a
	/// different symbol.
	private static let selected = [
		HybridUintConfiguration(splitExponent: 0, msbInToken: 0, lsbInToken: 0),
		HybridUintConfiguration(splitExponent: 2, msbInToken: 1, lsbInToken: 0),
	]
	private static let fallback = HybridUintConfiguration(
		splitExponent: 4, msbInToken: 2, lsbInToken: 0)
	private static let tokens = [
		Token(context: 0, value: 3), Token(context: 1, value: 5),
		Token(context: 0, value: 9), Token(context: 1, value: 12),
		Token(context: 0, value: 37),
	]

	/// A 32-symbol alphabet wide enough that the fallback configuration's
	/// symbols exist too, so a misrouted token yields different bits rather
	/// than an out-of-range read. The two codes differ so that a token read
	/// from the wrong histogram does too.
	private static let prefixCodes = [
		PrefixCode(
			depths: [UInt8](repeating: 5, count: 32), bits: (0..<32).map(UInt16.init)),
		PrefixCode(
			depths: [UInt8](repeating: 5, count: 32),
			bits: (0..<32).map { UInt16(31 - $0) }),
	]

	private static func writtenBits(_ writer: BitWriter) -> (Int, [UInt8]) {
		(writer.bitsWritten, writer.bytes)
	}

	private static func prefixCode(
		configurations: [HybridUintConfiguration]?
	) -> EntropyCode {
		EntropyCode(
			contextMap: [0, 1], prefixCodes: prefixCodes,
			uintConfigurations: configurations, logAlphabetSize: 15)
	}

	/// What the configurations and the codes' depths and bits dictate, composed
	/// by hand.
	private static func expectedPrefixBits(
		_ tokens: [Token], configurations: [HybridUintConfiguration]?
	) -> BitWriter {
		var writer = BitWriter()
		for token in tokens {
			let histogram = Int(token.context)
			let result = (configurations?[histogram] ?? fallback).encode(token.value)
			let code = prefixCodes[histogram]
			writer.write(
				Int(code.depths[Int(result.symbol)]),
				UInt64(code.bits[Int(result.symbol)]))
			writer.write(Int(result.bitCount), UInt64(result.bits))
		}
		return writer
	}

	private static func ansCode(configurations: [HybridUintConfiguration]?) -> EntropyCode {
		let histograms = [
			[UInt32](repeating: 1, count: 32),
			(1...32).map(UInt32.init),
		].map { ANSEncodingHistogram.computeBest(counts: $0, strategy: .precise) }
		return EntropyCode(
			contextMap: [0, 1], prefixCodes: [], ansHistograms: histograms,
			uintConfigurations: configurations, logAlphabetSize: 8)
	}

	@Test("each selected configuration changes the symbols, so these tests can tell")
	func configurationsDisagree() {
		for token in Self.tokens {
			let selected = Self.selected[Int(token.context)].encode(token.value)
			#expect(selected.symbol != Self.fallback.encode(token.value).symbol)
			#expect(
				selected.symbol
					!= Self.selected[1 - Int(token.context)].encode(token.value)
					.symbol)
		}
	}

	@Test("a staged prefix section encodes with a non-default uint configuration")
	func prefixSectionUsesSelectedConfiguration() {
		var section = SectionWriter()
		for token in Self.tokens { section.write(token: token) }
		section.flush(code: Self.prefixCode(configurations: Self.selected))
		let expected = Self.expectedPrefixBits(Self.tokens, configurations: Self.selected)
		#expect(Self.writtenBits(section.finished()) == Self.writtenBits(expected))
	}

	@Test("a staged prefix section without selected configurations uses the default")
	func prefixSectionFallsBackToDefault() {
		var section = SectionWriter()
		for token in Self.tokens { section.write(token: token) }
		section.flush(code: Self.prefixCode(configurations: nil))
		let expected = Self.expectedPrefixBits(Self.tokens, configurations: nil)
		#expect(Self.writtenBits(section.finished()) == Self.writtenBits(expected))
	}

	@Test("a staged ANS section encodes with a non-default uint configuration")
	func ansSectionUsesSelectedConfiguration() throws {
		let code = Self.ansCode(configurations: Self.selected)
		var section = SectionWriter()
		for token in Self.tokens { section.write(token: token) }
		section.flush(code: code)

		var expected = BitWriter()
		ANSTokenWriter.write(
			contextMapTokens: Self.tokens.map {
				LZ77.EncodedToken(token: $0, isLength: false)
			}, contextMap: code.contextMap,
			infoTables: try #require(code.ansInfoTables),
			uintConfigurations: Self.selected, lengthSymbolOffset: 0,
			writer: &expected)
		#expect(Self.writtenBits(section.finished()) == Self.writtenBits(expected))
	}

	@Test("a single token written through BitWriter uses the selected configuration")
	func bitWriterTokenUsesSelectedConfiguration() {
		let code = Self.prefixCode(configurations: Self.selected)
		var actual = BitWriter()
		for token in Self.tokens { actual.write(token: token, code: code) }
		let expected = Self.expectedPrefixBits(Self.tokens, configurations: Self.selected)
		#expect(Self.writtenBits(actual) == Self.writtenBits(expected))
	}
}
