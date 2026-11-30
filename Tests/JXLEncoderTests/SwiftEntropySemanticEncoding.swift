@testable import JXLEncoder

enum SwiftEntropySemanticEncoding {
	private struct TreeNode {
		let property: Int
		let splitValue: Int32
		let left: Int
		let right: Int
		let predictor: Int
		let offset: Int64
		let multiplier: UInt32

		var fields: [Int64] {
			[
				Int64(property), Int64(splitValue), Int64(left), Int64(right),
				Int64(predictor), offset, Int64(multiplier),
			]
		}
	}

	private static func decodeTree(_ tokens: [Token]) -> ([[Int64]], [[Token]]) {
		var nodes: [TreeNode] = []
		var chunks: [[Token]] = []
		var index = 0
		var toDecode = 1
		var leafCount = 0
		while toDecode > 0 {
			toDecode -= 1
			let start = index
			let property = Int(tokens[index].value) - 1
			index += 1
			if property == -1 {
				let predictor = Int(tokens[index].value)
				let packedOffset = tokens[index + 1].value
				let offset = Int64(
					Int32(
						bitPattern: (packedOffset >> 1)
							^ (0 &- (packedOffset & 1))))
				let multiplierLog = Int(tokens[index + 2].value)
				let multiplier = (tokens[index + 3].value + 1) << multiplierLog
				index += 4
				nodes.append(
					TreeNode(
						property: -1, splitValue: 0, left: leafCount,
						right: 0,
						predictor: predictor, offset: offset,
						multiplier: multiplier))
				leafCount += 1
			} else {
				let packed = tokens[index].value
				let splitValue = Int32(
					bitPattern: (packed >> 1) ^ (0 &- (packed & 1)))
				index += 1
				nodes.append(
					TreeNode(
						property: property, splitValue: splitValue,
						left: nodes.count + toDecode + 1,
						right: nodes.count + toDecode + 2,
						predictor: 0, offset: 0, multiplier: 1))
				toDecode += 2
			}
			chunks.append(Array(tokens[start..<index]))
		}
		precondition(index == tokens.count)
		return (nodes.map(\.fields), chunks)
	}

	static func histogram(
		counts: [Int], logAlphaSize: Int, strategy: ANSHistogramStrategy = .precise
	) -> SemanticDump {
		precondition((5...8).contains(logAlphaSize))
		precondition(counts.count <= 256)
		precondition(((counts.count + 15) / 16) * 16 <= (1 << logAlphaSize))
		precondition(counts.allSatisfy { $0 >= 0 && $0 <= Int(UInt32.max) })
		precondition(counts.reduce(UInt64(0)) { $0 + UInt64($1) } <= UInt64(UInt32.max))
		let selected = ANSEncodingHistogram.computeBest(
			counts: counts.map(UInt32.init), strategy: strategy)
		let normalized = selected.normalizedCounts
		let alphabetSize = selected.alphabetSize
		let symbols =
			alphabetSize == 0
			? []
			: ANSInfoTable.build(
				distribution: normalized, alphabetSize: alphabetSize,
				logAlphaSize: logAlphaSize)
		var writer = BitWriter()
		selected.write(to: &writer)
		var dump = SemanticDump()
		dump.record(
			"entropy.histogram.normalized",
			.integers(Array(normalized.prefix(alphabetSize)).map(Int64.init)))
		let symbolCount = counts.filter { $0 > 0 }.count
		let serializedMethod =
			selected.method == 0 ? 0 : (symbolCount <= 2 ? 1 : 2)
		dump.record(
			"entropy.histogram.serialized_method", .integers([Int64(serializedMethod)]))
		dump.record(
			"entropy.histogram.serialized_shift",
			.integers([
				Int64(serializedMethod == 2 ? selected.method - 1 : -1)
			]))
		dump.record("entropy.histogram.alphabet_size", .integers([Int64(alphabetSize)]))
		dump.record("entropy.histogram.log_alpha_size", .integers([Int64(logAlphaSize)]))
		dump.record("entropy.histogram.freqs", .integers(symbols.map { Int64($0.freq) }))
		dump.record(
			"entropy.histogram.reverse_map",
			.integers(symbols.flatMap { $0.reverseMap.map(Int64.init) }))
		dump.record("entropy.histogram.bit_count", .integers([Int64(writer.bitsWritten)]))
		dump.record("entropy.histogram.bytes", .integers(writer.bytes.map(Int64.init)))
		return dump
	}

	static func clusters(histograms: [Histogram], limit: Int? = nil) -> SemanticDump {
		if let limit { precondition(limit > 0) }
		let result =
			limit.map {
				HistogramCluster.cluster(histograms, limit: $0)
			} ?? HistogramCluster.cluster(histograms)
		var dump = SemanticDump()
		var inputCosts = histograms
		for index in inputCosts.indices { inputCosts[index].computeBitCost() }
		dump.record(
			"entropy.clusters.input_shannon_entropy",
			.floats(inputCosts.map(\.bitCost)))
		dump.record(
			"entropy.clusters.output_shannon_entropy",
			.floats(result.clusters.map(\.bitCost)))
		dump.record("entropy.clusters.map", .integers(result.contextMap.map(Int64.init)))
		dump.record("entropy.clusters.count", .integers([Int64(result.clusters.count)]))
		let lengths = result.clusters.map { cluster in
			(cluster.counts.lastIndex(where: { $0 > 0 }) ?? -1) + 1
		}
		dump.record(
			"entropy.clusters.alphabet_lengths",
			.integers(lengths.map(Int64.init)))
		dump.record(
			"entropy.clusters.total_counts",
			.integers(result.clusters.map { Int64($0.totalCount) }))
		dump.record(
			"entropy.clusters.histogram_counts",
			.integers(
				zip(result.clusters, lengths).flatMap { cluster, length in
					cluster.counts.prefix(length).map(Int64.init)
				}))
		dump.record(
			"entropy.clusters.input_total_count",
			.integers([Int64(histograms.reduce(0) { $0 + $1.totalCount })]))
		dump.record(
			"entropy.clusters.output_total_count",
			.integers([Int64(result.clusters.reduce(0) { $0 + $1.totalCount })]))
		return dump
	}

	static func contextMap(
		entries: [UInt8], numHistograms: Int
	) throws -> SemanticDump {
		guard (1...256).contains(numHistograms),
			!entries.isEmpty, entries.count <= 1_000_000,
			entries.allSatisfy({ Int($0) < numHistograms })
		else {
			throw SemanticDumpError.unimplemented
		}
		let prepared = ContextMapEncoding.prepare(
			entries, numHistograms: numHistograms)
		var writer = BitWriter()
		ContextMapEncoding.write(prepared, to: &writer)
		var dump = SemanticDump()
		dump.record("entropy.context_map.entries", .integers(entries.map(Int64.init)))
		dump.record("entropy.context_map.num_histograms", .integers([Int64(numHistograms)]))
		let simple: Bool
		let entryBits: Int
		let useMTF: Bool
		let selected: EntropyCodeWriter.Prepared?
		switch prepared.representation {
		case .simple(let bits):
			simple = true
			entryBits = bits
			useMTF = false
			selected = nil
		case .raw:
			simple = false
			entryBits = -1
			useMTF = false
			selected = prepared.raw
		case .moveToFront:
			simple = false
			entryBits = -1
			useMTF = true
			selected = prepared.moveToFront
		}
		let usePrefix = selected.map { $0.usesPrefixCode ? 1 : 0 } ?? -1
		dump.record("entropy.context_map.simple", .integers([simple ? 1 : 0]))
		dump.record("entropy.context_map.entry_bits", .integers([Int64(entryBits)]))
		dump.record("entropy.context_map.use_mtf", .integers([useMTF ? 1 : 0]))
		dump.record("entropy.context_map.use_prefix_code", .integers([Int64(usePrefix)]))
		dump.record(
			"entropy.context_map.token_count",
			.integers([
				Int64(selected?.tokens.count ?? -1)
			]))
		dump.record(
			"entropy.context_map.token_count_status",
			.integers([selected == nil ? 0 : (useMTF ? 2 : 1)]))
		dump.record(
			"entropy.context_map.mtf_entries",
			.integers(prepared.transformedEntries.map(Int64.init)))
		dump.record(
			"entropy.context_map.simple_cost",
			.integers([
				ceilLog2Nonzero(numHistograms) < 4
					? Int64(ceilLog2Nonzero(numHistograms) * entries.count) : -1
			]))
		if let raw = prepared.raw, let mtf = prepared.moveToFront {
			dump.record(
				"entropy.context_map.raw_cost",
				.integers([Int64(raw.estimatedCost)]))
			dump.record(
				"entropy.context_map.mtf_cost",
				.integers([Int64(mtf.estimatedCost)]))
			dump.record(
				"entropy.context_map.raw_token_count",
				.integers([Int64(raw.tokens.count)]))
			dump.record(
				"entropy.context_map.mtf_token_count",
				.integers([Int64(mtf.tokens.count)]))
		}
		dump.record("entropy.context_map.bit_count", .integers([Int64(writer.bitsWritten)]))
		dump.record("entropy.context_map.bytes", .integers(writer.bytes.map(Int64.init)))
		return dump
	}

	/// A prepared tree for groups whose DC image holds `dcPixels` samples in
	/// total, split across `groupCount` groups.
	static func preparedTree(dcPixels: Int, groupCount: Int) -> ContextTree.Prepared {
		let share = dcPixels / groupCount
		let groups = (0..<groupCount).map { index in
			var group = DCGroupData(widthInBlocks: 1, heightInBlocks: 1)
			let count = index == groupCount - 1 ? dcPixels - share * index : share
			group.quantDC = [[Int32](repeating: 0, count: count), [], []]
			return group
		}
		return ContextTree.prepare(groups: groups, jpegTranscode: false)
	}

	/// The tree for one group of `widthInBlocks` x `heightInBlocks`, whose
	/// control fields hold `2 * cmap + 3 * blocks` samples.
	static func preparedTree(widthInBlocks: Int, heightInBlocks: Int)
		-> ContextTree.Prepared
	{
		ContextTree.prepare(
			groups: [
				DCGroupData(
					widthInBlocks: widthInBlocks, heightInBlocks: heightInBlocks
				)
			],
			jpegTranscode: false)
	}

	static func tree(_ prepared: ContextTree.Prepared, root: Int) -> SemanticDump {
		let tokens = prepared.tokens
		let (nodes, _) = decodeTree(tokens)
		let fullTokens = tokens.flatMap { [Int64($0.context), Int64($0.value)] }
		let projected = projectedTree(fullTokens: fullTokens, root: root)
		var dump = SemanticDump()
		for field in ["node_count", "nodes", "token_count", "tokens"] {
			if let value = projected.fields["entropy.tree.\(field)"] {
				dump.record("entropy.tree.\(field)", value)
			}
		}
		dump.record("entropy.tree.full_token_count", .integers([Int64(tokens.count)]))
		dump.record("entropy.tree.full_tokens", .integers(fullTokens))
		dump.record("entropy.tree.full_node_count", .integers([Int64(nodes.count)]))
		dump.record("entropy.tree.full_nodes", .integers(nodes.flatMap { $0 }))
		dump.record("entropy.tree.component_root", .integers([Int64(root)]))
		return dump
	}

	static func projectedTree(fullTokens: [Int64], root: Int) -> SemanticDump {
		precondition(fullTokens.count.isMultiple(of: 2))
		let tokens = stride(from: 0, to: fullTokens.count, by: 2).map {
			Token(context: UInt32(fullTokens[$0]), value: UInt32(fullTokens[$0 + 1]))
		}
		let (nodes, chunks) = decodeTree(tokens)
		precondition(nodes.indices.contains(root))
		var subtree = [root]
		var cursor = 0
		while cursor < subtree.count {
			let fields = nodes[subtree[cursor]]
			if fields[0] >= 0 {
				subtree.append(Int(fields[2]))
				subtree.append(Int(fields[3]))
			}
			cursor += 1
		}
		let rebase = Dictionary(uniqueKeysWithValues: subtree.enumerated().map { ($1, $0) })
		var leafCount = 0
		let projectedNodes = subtree.flatMap { original -> [Int64] in
			var fields = nodes[original]
			if fields[0] >= 0 {
				fields[2] = Int64(rebase[Int(fields[2])]!)
				fields[3] = Int64(rebase[Int(fields[3])]!)
			} else {
				fields[2] = Int64(leafCount)
				leafCount += 1
			}
			return fields
		}
		let projectedTokens = subtree.flatMap { chunks[$0] }.flatMap {
			[Int64($0.context), Int64($0.value)]
		}
		var dump = SemanticDump()
		dump.record("entropy.tree.node_count", .integers([Int64(subtree.count)]))
		dump.record("entropy.tree.nodes", .integers(projectedNodes))
		dump.record(
			"entropy.tree.token_count", .integers([Int64(projectedTokens.count / 2)]))
		dump.record("entropy.tree.tokens", .integers(projectedTokens))
		return dump
	}

	static func treeEntropy(
		tokens: [Token], contextMapOverride: [UInt8]? = nil
	) -> SemanticDump {
		let histograms = HistogramCluster.buildHistograms(
			tokens: tokens, contextMap: nil, contextCount: ContextTree.treeContextCount)
		let optimizedCode = HistogramCluster.optimizeEntropyCode(
			tokens: tokens, contextCount: ContextTree.treeContextCount)
		let code =
			contextMapOverride.map {
				EntropyCode(contextMap: $0, prefixCodes: optimizedCode.prefixCodes)
			} ?? optimizedCode
		var codeWriter = BitWriter()
		EntropyCodeWriter.writeHistograms(code, writer: &codeWriter)
		var streamWriter = BitWriter()
		EntropyCodeWriter.writeHistograms(code, writer: &streamWriter)
		for token in tokens { streamWriter.write(token: token, code: code) }
		var fullWriter = BitWriter()
		fullWriter.write(1, 1)
		EntropyCodeWriter.write(code, writer: &fullWriter)
		for token in tokens { fullWriter.write(token: token, code: code) }
		var dump = SemanticDump()
		dump.record(
			"entropy.tree_entropy.context_map",
			.integers(code.contextMap.map(Int64.init)))
		dump.record(
			"entropy.tree_entropy.histogram_counts",
			.integers(histograms.flatMap { $0.counts.map(Int64.init) }))
		dump.record(
			"entropy.tree_entropy.tokens",
			.integers(tokens.flatMap { [Int64($0.context), Int64($0.value)] }))
		dump.record(
			"entropy.tree_entropy.prefix_code_count",
			.integers([Int64(code.prefixCodes.count)]))
		dump.record(
			"entropy.tree_entropy.prefix_depths",
			.integers(code.prefixCodes.flatMap { $0.depths.map(Int64.init) }))
		dump.record(
			"entropy.tree_entropy.prefix_bits",
			.integers(code.prefixCodes.flatMap { $0.bits.map(Int64.init) }))
		dump.record("entropy.tree_entropy.use_prefix_code", .integers([1]))
		dump.record(
			"entropy.tree_entropy.code_bit_count",
			.integers([Int64(codeWriter.bitsWritten)]))
		dump.record(
			"entropy.tree_entropy.code_bytes",
			.integers(codeWriter.bytes.map(Int64.init)))
		dump.record(
			"entropy.tree_entropy.bit_count",
			.integers([Int64(streamWriter.bitsWritten)]))
		dump.record(
			"entropy.tree_entropy.bytes", .integers(streamWriter.bytes.map(Int64.init)))
		dump.record(
			"entropy.tree_entropy.stream_bit_count",
			.integers([Int64(streamWriter.bitsWritten)]))
		dump.record(
			"entropy.tree_entropy.stream_bytes",
			.integers(streamWriter.bytes.map(Int64.init)))
		dump.record(
			"entropy.tree_entropy.full_bit_count",
			.integers([Int64(fullWriter.bitsWritten)]))
		dump.record(
			"entropy.tree_entropy.full_bytes",
			.integers(fullWriter.bytes.map(Int64.init)))
		return dump
	}

	/// The production DC token stream of `data` under `tree`.
	static func modularTokens(
		data: DCGroupData, tree: ContextTree.Prepared
	) throws -> SemanticDump {
		let tokens = try DCGroupEncoder.dcTokenStream(
			data: data, groupIndex: 0, tree: tree)
		var dump = SemanticDump()
		dump.record("entropy.modular.token_count", .integers([Int64(tokens.count)]))
		dump.record(
			"entropy.modular.tokens",
			.integers(tokens.flatMap { [Int64($0.context), Int64($0.value)] }))
		return dump
	}

	/// The production metadata token stream of `data` under `tree`.
	static func acMetadataTokens(
		data: DCGroupData, tree: ContextTree.Prepared
	) throws -> SemanticDump {
		let tokens = try DCGroupEncoder.metadataTokenStream(
			data: data, streamID: 1 + 2 * tree.dcGroupCount, tree: tree)
		var dump = SemanticDump()
		dump.record("entropy.ac_metadata.token_count", .integers([Int64(tokens.count)]))
		dump.record(
			"entropy.ac_metadata.tokens",
			.integers(tokens.flatMap { [Int64($0.context), Int64($0.value)] }))
		return dump
	}

	/// Each metadata leaf's context mapped to its rank among the metadata
	/// subtree's leaves. A merged tree numbers its leaves across the metadata and
	/// DC subtrees together, while a reference tree built for the metadata alone
	/// numbers only its own.
	static func metadataContextRanks(_ tree: ContextTree.Prepared) -> [UInt32: Int64] {
		var contexts: [UInt32] = []
		var pending = [1]
		while let index = pending.popLast() {
			switch tree.nodes[index] {
			case .leaf(_, let context): contexts.append(context)
			case .split(_, _, let greater, let notGreater):
				pending.append(greater)
				pending.append(notGreater)
			}
		}
		return Dictionary(
			uniqueKeysWithValues: contexts.sorted().enumerated().map {
				($1, Int64($0))
			})
	}

	static func acTokens(
		group: Encoder.ACGroupCompute, order: [[Int]],
		blockContextMap: JPEGBlockContextMap.Result
	) -> SemanticDump {
		var writer = SectionWriter(mode: .staging(.staticAC))
		ACGroupEncoder.tokenizeGroup(
			coefficients: group.coefficients,
			widthInBlocks: group.widthInBlocks,
			heightInBlocks: group.heightInBlocks,
			subsampling: .none,
			order: order,
			blockContextMap: blockContextMap,
			rawQuantField: group.quantField,
			writer: &writer)
		let tokens = writer.staged.compactMap { record -> Token? in
			guard case .token(let context, let value) = record else { return nil }
			return Token(context: context, value: value)
		}
		var dump = SemanticDump()
		dump.record(
			"entropy.ac_tokens.context_count",
			.integers([Int64(blockContextMap.numContexts)]))
		dump.record(
			"entropy.ac_tokens.contexts", .integers(tokens.map { Int64($0.context) }))
		dump.record("entropy.ac_tokens.token_count", .integers([Int64(tokens.count)]))
		dump.record("entropy.ac_tokens.values", .integers(tokens.map { Int64($0.value) }))
		return dump
	}

	static func tokenStreams(tokens: [[Token]], code: EntropyCode) -> SemanticDump {
		var lengths: [Int64] = []
		var records: [Int64] = []
		var bitCounts: [Int64] = []
		var bytes: [Int64] = []
		var codeWriter = BitWriter()
		EntropyCodeWriter.write(code, writer: &codeWriter)
		for (index, stream) in tokens.enumerated() {
			lengths.append(Int64(stream.count))
			records.append(contentsOf: [Int64(index), Int64(stream.count)])
			records.append(
				contentsOf: stream.flatMap { [Int64($0.context), Int64($0.value)] })
			var section = SectionWriter(mode: .staging(.staticAC))
			for token in stream { section.write(token: token) }
			section.flush(code: code)
			let writer = section.finished()
			bitCounts.append(Int64(writer.bitsWritten))
			bytes.append(contentsOf: writer.bytes.map(Int64.init))
		}
		var dump = SemanticDump()
		dump.record(
			"entropy.streams.transmitted_context_count",
			.integers([Int64(code.transmittedContextCount)]))
		dump.record(
			"entropy.streams.code_kind", .integers([code.ansInfoTables == nil ? 0 : 1]))
		dump.record(
			"entropy.streams.code_bit_count", .integers([Int64(codeWriter.bitsWritten)])
		)
		dump.record(
			"entropy.streams.code_bytes", .integers(codeWriter.bytes.map(Int64.init)))
		dump.record("entropy.streams.count", .integers([Int64(tokens.count)]))
		dump.record("entropy.streams.lengths", .integers(lengths))
		dump.record("entropy.streams.tokens", .integers(records))
		dump.record("entropy.streams.bit_counts", .integers(bitCounts))
		dump.record("entropy.streams.bytes", .integers(bytes))
		return dump
	}

	static func coefficientOrder(counts: [Int64]) -> SemanticDump {
		precondition(counts.count == DCT.blockSize && counts.allSatisfy { $0 >= 0 })
		let result = CoeffOrder.computeOrder(counts: counts)
		var dump = SemanticDump()
		dump.record("entropy.coefficient_order.counts", .integers(counts))
		dump.record(
			"entropy.coefficient_order.order", .integers(result.order.map(Int64.init)))
		dump.record(
			"entropy.coefficient_order.is_default",
			.integers([result.isDefault ? 1 : 0]))
		return dump
	}
}

extension JPEGBlockContextMap.Result {
	/// Four categories for DCT8 blocks: luma in 0, the two chroma channels in 2.
	static let tinyEquivalent = JPEGBlockContextMap.Result(
		thresholds: [],
		contextMap: [UInt8](repeating: 0, count: 13) + [UInt8](repeating: 2, count: 26),
		numContexts: 4)
}
