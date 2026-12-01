//
//  SectionWriter.swift
//  JXLEncoder
//
//  Lets a section be written either straight out with a fixed entropy code, or
//  staged so the code can be optimised for the image before anything is
//  emitted.
//
//  Optimising is worth a lot on small images: per-image codes drop the
//  contexts the image never used.
//

/// One entry in a staged section: either a token to be entropy coded once the
/// code is known, or bits that bypass entropy coding.
enum StagedRecord: Sendable {
	/// The token's original context, unmapped — mapping through the base
	/// code's context map happens when the optimized code is built, so the
	/// full context space stays measurable until then.
	case token(context: UInt32, value: UInt32)
	/// `value` is declared before `count` on purpose: the 8-byte-aligned
	/// `UInt64` must come first for the case to pack into a 16-byte stride
	/// (`count` first leaves it at 24, the same as an `Int` count — a no-op).
	/// `count` is a bit width, always ≤ 64 here, so `UInt8` is ample.
	case rawBits(value: UInt64, count: UInt8)
}

public struct SectionWriter: Sendable {
	public enum Mode: Sendable {
		/// Emit immediately with a code fixed in advance.
		case direct(EntropyCode)
		/// Record, so a code can be built from the actual statistics. The
		/// associated code supplies the context map used while staging.
		case staging(EntropyCode)
	}

	var mode: Mode
	var writer = BitWriter()
	var staged: [StagedRecord] = []
	/// Added to every token's context, so an AC group's tokens land in its
	/// histogram set's slice of the context space (libjxl `context_offset`,
	/// enc_group.cc:543-561).
	let contextOffset: UInt32

	public init(mode: Mode) {
		self.init(mode: mode, contextOffset: 0)
	}

	init(mode: Mode, contextOffset: UInt32) {
		self.mode = mode
		self.contextOffset = contextOffset
	}

	/// Wraps bits produced elsewhere, for sections written directly rather than
	/// through the token path.
	init(prewritten: BitWriter) {
		mode = .direct(.staticAC)
		writer = prewritten
		contextOffset = 0
	}

	public var bitsWritten: Int { writer.bitsWritten }

	mutating func write(token: Token) {
		let token = Token(context: token.context + contextOffset, value: token.value)
		switch mode {
		case .direct(let code):
			writer.write(token: token, code: code)
		case .staging:
			staged.append(.token(context: token.context, value: token.value))
		}
	}

	/// Bits that are part of the section but not entropy coded — section
	/// headers and the like.
	mutating func writeRaw(_ count: Int, _ value: UInt64) {
		switch mode {
		case .direct:
			writer.write(count, value)
		case .staging:
			staged.append(.rawBits(value: value, count: UInt8(count)))
		}
	}

	/// Bits that open an empty section, ahead of its entropy-coded stream in
	/// either mode — unlike `writeRaw`, which stages them and so rules out
	/// ANS for the whole frame. Only valid before anything else is written.
	mutating func writeUnstaged(_ count: Int, _ value: UInt64) {
		precondition(
			staged.isEmpty && writer.bitsWritten == 0,
			"unstaged bits must open the section")
		writer.write(count, value)
	}

	/// Replays staged records through a finished code, whose context map must
	/// span the full context space the tokens were staged with.
	mutating func flush(code: EntropyCode) {
		guard case .staging = mode else { return }
		if let infoTables = code.ansInfoTables {
			flushANS(contextMap: code.contextMap, infoTables: infoTables)
		} else {
			for record in staged {
				switch record {
				case .token(let context, let value):
					writer.write(
						token: Token(context: context, value: value),
						code: code)
				case .rawBits(let value, let count):
					writer.write(Int(count), value)
				}
			}
		}
		staged = []
		mode = .direct(code)
	}

	/// ANS requires the whole token stream up front (it encodes in reverse),
	/// unlike the prefix path's one-token-at-a-time replay above — so this
	/// only holds for a section whose `staged` records are all tokens.
	/// `SectionOptimizer` only calls it for AC sections, which are: DC
	/// sections interleave raw header bits with tokens
	/// (`DCGroupEncoder.write`), which ANS cannot split mid-stream.
	private mutating func flushANS(contextMap: [UInt8], infoTables: [[ANSEncSymbolInfo]]) {
		var tokens: [Token] = []
		tokens.reserveCapacity(staged.count)
		for record in staged {
			switch record {
			case .token(let context, let value):
				tokens.append(Token(context: context, value: value))
			case .rawBits:
				preconditionFailure("ANS sections must not interleave raw bits")
			}
		}
		ANSTokenWriter.write(
			tokens: tokens, contextMap: contextMap, infoTables: infoTables,
			writer: &writer)
	}

	public func finished() -> BitWriter { writer }
}

enum SectionOptimizer {
	static func modularCode(
		tokenStreams: [[Token]], contextCount: Int, extraDCPrecision: UInt8,
		/// A streaming DC group's local stream: libjxl `ChooseUintConfigs` keeps
		/// the default uint config for every histogram and log_alpha 8
		/// (enc_ans.cc:719-743).
		streaming: Bool = false
	) -> EntropyCode {
		precondition(contextCount > 0)
		let tokens = tokenStreams.flatMap { $0 }
		let defaultConfiguration = HybridUintConfiguration(
			splitExponent: 4, msbInToken: 2, lsbInToken: 0)
		func histograms(_ configurations: [HybridUintConfiguration]) -> [Histogram] {
			var result = [Histogram](repeating: Histogram(), count: contextCount)
			for token in tokens {
				let symbol = configurations[Int(token.context)].encode(token.value)
					.symbol
				precondition(symbol < 256)
				result[Int(token.context)].add(symbol)
			}
			return result
		}

		let source = histograms(
			[HybridUintConfiguration](
				repeating: defaultConfiguration, count: contextCount))
		let usePrefix = usesPrefixCode(
			originalHistograms: source, totalTokens: tokens.count)
		let (initialClusters, symbols) = HistogramCluster.fastCluster(
			source, maxHistograms: Self.clustersLimit)
		let initial = HistogramCluster.reindex(symbols: symbols, clusters: initialClusters)
		let defaultCandidates = [
			defaultConfiguration,
			HybridUintConfiguration(splitExponent: 4, msbInToken: 1, lsbInToken: 2),
			HybridUintConfiguration(splitExponent: 0, msbInToken: 0, lsbInToken: 0),
			HybridUintConfiguration(splitExponent: 2, msbInToken: 0, lsbInToken: 1),
		]
		let candidates = extraDCPrecision == 0 ? [defaultConfiguration] : defaultCandidates
		let alphaForSignaling = ANSConstants.logAlphaSize
		var configurations = [HybridUintConfiguration](
			repeating: defaultConfiguration, count: initial.clusters.count)
		for histogramIndex in initial.clusters.indices
		where extraDCPrecision != 0 && !streaming {
			var bestCost = Float.greatestFiniteMagnitude
			for candidate in candidates {
				var counts = Histogram()
				var extraBitCost: Float = 0
				var valid = true
				for token in tokens
				where Int(initial.contextMap[Int(token.context)]) == histogramIndex
				{
					let encoded = candidate.encode(token.value)
					guard encoded.symbol < 256 else {
						valid = false
						break
					}
					counts.add(encoded.symbol)
					extraBitCost += Float(encoded.bitCount)
				}
				guard valid else { continue }
				var configWriter = BitWriter()
				PrefixCodeWriter.writeUintConfigs(
					[candidate], logAlphaSize: alphaForSignaling,
					writer: &configWriter)
				let cost =
					ANSEncodingHistogram.computeBest(
						counts: counts.counts, strategy: .fast
					).cost
					+ extraBitCost + Float(configWriter.bitsWritten)
				if cost < bestCost {
					bestCost = cost
					configurations[histogramIndex] = candidate
				}
			}
		}
		let contextConfigurations = initial.contextMap.map { configurations[Int($0)] }
		let sourceByContext = histograms(contextConfigurations)
		let finalHistograms = initial.contextMap.indices.reduce(
			[Histogram](repeating: Histogram(), count: configurations.count)
		) { current, context in
			var updated = current
			updated[Int(initial.contextMap[context])].add(sourceByContext[context])
			return updated
		}
		let result = (clusters: finalHistograms, contextMap: initial.contextMap)
		var maxSymbol: UInt32 = 0
		for token in tokens {
			let histogram = Int(result.contextMap[Int(token.context)])
			maxSymbol = max(
				maxSymbol, configurations[histogram].encode(token.value).symbol)
		}
		let logAlpha =
			usePrefix
			? PrefixCodeWriter.prefixMaxBits
			: (streaming
				? 8
				: extraDCPrecision == 0
					? 7
					: min(8, max(5, ceilLog2Nonzero(Int(maxSymbol) + 1))))
		let ansHistograms: [ANSEncodingHistogram]? =
			usePrefix
			? nil
			: result.clusters.map {
				ANSEncodingHistogram.computeBest(
					counts: $0.counts, strategy: .approximate)
			}
		let prefixCodes = HistogramCluster.buildPrefixCodes(result.clusters)
		let selectedConfigurations = extraDCPrecision == 0 ? nil : configurations
		var code: EntropyCode
		if let ansHistograms {
			code = EntropyCode(
				contextMap: result.contextMap, prefixCodes: prefixCodes,
				ansHistograms: ansHistograms,
				uintConfigurations: selectedConfigurations,
				logAlphabetSize: logAlpha)
		} else {
			code = EntropyCode(
				contextMap: result.contextMap, prefixCodes: prefixCodes,
				uintConfigurations: selectedConfigurations,
				logAlphabetSize: logAlpha)
		}
		return code
	}

	/// libjxl streaming AC histograms (EncodeGlobalACInfo enc_frame.cc:1252-1327,
	/// BuildAndStoreEntropyCodes enc_ans.cc:915-1017, OutputAcGlobal 2003-2045).
	/// Each histogram set (one per DC group, in order) clusters its own slice of
	/// the context space under the cluster budget left by earlier sets, reusing
	/// their already-encoded histograms. Set 0 alone decides prefix vs ANS and
	/// prepends the fixed flat histogram. Unused histograms are dropped and the
	/// rest renumbered by first use before every AC section is flushed.
	static func optimizeStreaming(
		sections: inout [SectionWriter], range: Range<Int>,
		histogramSetCount: Int, contextsPerSet: Int
	) -> EntropyCode {
		var histograms = [Histogram](
			repeating: Histogram(), count: histogramSetCount * contextsPerSet)
		for index in range {
			for record in sections[index].staged {
				guard case .token(let context, let value) = record else {
					preconditionFailure(
						"streaming AC sections stage only tokens")
				}
				histograms[Int(context)].add(UintCoder.encode(value).token)
			}
		}

		func slice(_ set: Int) -> [Histogram] {
			Array(histograms[(set * contextsPerSet)..<((set + 1) * contextsPerSet)])
		}
		let first = slice(0)
		let usePrefix = usesPrefixCode(
			originalHistograms: first,
			totalTokens: first.reduce(0) { $0 + $1.totalCount })

		var encodedANS: [ANSEncodingHistogram] = []
		var encodedPrefix: [PrefixCode] = []
		var previous: [Histogram] = []
		func append(_ clusters: [Histogram]) {
			if usePrefix {
				let codes = HistogramCluster.buildPrefixCodes(clusters)
				encodedPrefix += codes
				previous += codes.map { Histogram(encodedPrefix: $0) }
			} else {
				let encoded = clusters.map {
					ANSEncodingHistogram.computeBest(
						counts: $0.counts, strategy: .approximate)
				}
				encodedANS += encoded
				previous += encoded.map { Histogram(encodedANS: $0) }
			}
		}
		append([Histogram.flat(alphabetSize: ANSConstants.maxAlphabetSize)])

		var contextMap: [UInt8] = []
		for set in 0..<histogramSetCount {
			let budget = min(
				streamingClusterBudget(previousHistograms: previous.count),
				contextsPerSet)
			let (clusters, symbols) = HistogramCluster.fastCluster(
				slice(set), maxHistograms: budget, previous: previous)
			let reindexed = HistogramCluster.reindex(
				symbols: symbols, clusters: clusters, previousCount: previous.count)
			append(reindexed.clusters)
			contextMap += reindexed.contextMap
		}

		// RemoveUnusedHistograms: histograms renumber by first use, and any
		// that no context selects are dropped.
		var order: [Int] = []
		var renumbered: [UInt8: UInt8] = [:]
		contextMap = contextMap.map { entry in
			if let known = renumbered[entry] { return known }
			let next = UInt8(order.count)
			renumbered[entry] = next
			order.append(Int(entry))
			return next
		}
		let code: EntropyCode
		if usePrefix {
			code = EntropyCode(
				contextMap: contextMap, prefixCodes: order.map { encodedPrefix[$0] }
			)
		} else {
			code = EntropyCode(
				contextMap: contextMap, prefixCodes: [],
				ansHistograms: order.map { encodedANS[$0] }, logAlphabetSize: 8)
		}
		for index in range { sections[index].flush(code: code) }
		return code
	}

	/// New clusters one streaming set may add (enc_frame.cc:1306-1311).
	static func streamingClusterBudget(previousHistograms: Int) -> Int {
		let remaining = max(0, clustersLimit - previousHistograms)
		return remaining < 20 ? min(remaining, 4) : remaining / 4
	}

	/// libjxl's cluster limit (`kClustersLimit`, enc_context_map.h). Tiny's
	/// static tables pre-bucket the raw context space down to as few as 8
	/// entries before optimisation ever runs; clustering at the reference's
	/// own limit, directly over the tokens' original contexts, is rung 1's
	/// single largest recovered gap — see docs/gap-closure-plan.md Phase A/B.
	static let clustersLimit = 128

	/// Builds a code from every staged token across a set of sections, then
	/// replays them through it.
	///
	/// Clusters the *full* raw context space the tokens were staged with, not
	/// the base code's static buckets — the base code only supplied that
	/// space's size and is otherwise unused here. Contexts the image never
	/// used collapse away, which is most of them on a thumbnail, and contexts
	/// tiny's static tables would have pre-merged stay separable until the
	/// image's own statistics say otherwise.
	/// libjxl keeps prefix coding for short sections and when every original
	/// context has entropy below 1e-5.
	static let ansMinimumTokens = 100

	/// Cost of coding one cluster's tokens with `configuration`, as libjxl's
	/// kFast uint-config search scores it (enc_ans.cc:854-864): ANS population
	/// cost, then extra bits, then the config's own signaling widths, each
	/// added to a Float in that order.
	static func uintConfigCost(
		counts: Histogram, extraBits: Int, configuration: HybridUintConfiguration
	) -> Float {
		fatalError("unimplemented")
	}

	static func usesPrefixCode(
		originalHistograms: [Histogram], totalTokens: Int
	) -> Bool {
		guard totalTokens >= ansMinimumTokens else { return true }
		return originalHistograms.allSatisfy { original in
			var histogram = original
			histogram.computeBitCost()
			return histogram.bitCost < 1e-5
		}
	}

	static func optimize(
		sections: inout [SectionWriter],
		range: Range<Int>,
		baseCode: EntropyCode,
		/// Only ever true for the AC groups' entropy code — DC sections
		/// interleave raw header bits with tokens (`DCGroupEncoder.write`),
		/// which ANS cannot split mid-stream; see `SectionWriter.flushANS`.
		allowANS: Bool = false
	) -> EntropyCode {
		var histograms = [Histogram](
			repeating: Histogram(), count: baseCode.contextCount)
		var totalTokens = 0
		var hasRawBits = false

		for index in range {
			for record in sections[index].staged {
				switch record {
				case .token(let context, let value):
					totalTokens += 1
					let (symbol, _, _) = UintCoder.encode(value)
					histograms[Int(context)].add(symbol)
				case .rawBits:
					hasRawBits = true
				}
			}
		}

		let (clusters, contextMap) = HistogramCluster.cluster(
			histograms, limit: clustersLimit)
		let usePrefixCode = usesPrefixCode(
			originalHistograms: histograms, totalTokens: totalTokens)

		// `allowANS` alone isn't the real invariant — `flushANS` can only
		// replay a section that staged nothing but tokens, so that's derived
		// from what was actually staged rather than trusted from the caller.
		let ansHistograms: [ANSEncodingHistogram]? =
			allowANS && !hasRawBits && !usePrefixCode
			? clusters.map { histogram in
				ANSEncodingHistogram.computeBest(
					counts: histogram.counts, strategy: .approximate)
			} : nil
		// Building the real Huffman trees is wasted work whenever ANS is
		// selected — `EntropyCode`'s own prefixCodes go unused for encoding
		// in that case — except diagnostics still need them to measure
		// prefix-coded bits against the Shannon bound.
		let prefixCodes: [PrefixCode] =
			ansHistograms == nil || EntropyDiagnostics.sink != nil
			? HistogramCluster.buildPrefixCodes(clusters) : []

		// `contextMap` already spans the full raw context space — no base-code
		// composition needed, unlike the pre-bucketed approach this replaced.
		let optimized: EntropyCode
		if let ansHistograms {
			// Non-streaming VarDCT AC with LZ77 disabled uses log_alpha_size 7
			// (enc_ans.cc:725; LZ77 forced off at e4 by enc_frame.cc:1289-1293).
			optimized = EntropyCode(
				contextMap: contextMap, prefixCodes: prefixCodes,
				ansHistograms: ansHistograms, logAlphabetSize: 7)
		} else {
			optimized = EntropyCode(
				contextMap: contextMap, prefixCodes: prefixCodes)
		}

		if let sink = EntropyDiagnostics.sink {
			sink(
				EntropyDiagnostics.report(
					clusters: clusters, codes: prefixCodes,
					baseContexts: baseCode.contextCount))
		}

		for index in range {
			sections[index].flush(code: optimized)
		}
		return optimized
	}
}
