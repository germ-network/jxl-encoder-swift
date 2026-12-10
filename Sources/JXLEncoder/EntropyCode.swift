//
//  EntropyCode.swift
//  JXLEncoder
//
//  Entropy code tables (context map, prefix codes or ANS histograms,
//  hybrid-uint configurations, and token writer) for JPEG XL bitstreams.
//

/// A context map plus the prefix codes it selects between.
struct EntropyCode: Sendable {
	var uintConfigurations: [HybridUintConfiguration]? = nil
	let logAlphabetSize: Int

	let contextMap: [UInt8]
	let prefixCodes: [PrefixCode]
	/// Set when this code re-clusters an earlier one's buckets. The decoder
	/// needs a map over the original context space, so the two compose when the
	/// context map is written out.
	let originalContextMap: [UInt8]?
	/// The per-histogram ANS encoding tables, or nil for a prefix-coded code;
	/// built from `ansHistograms`, and non-nil exactly when they are. Non-nil
	/// selects ANS over prefix coding — real libjxl's per-code
	/// `use_prefix_code` bit. `prefixCodes` still holds a valid, unused
	/// prefix encoding in this case; only `EntropyCodeWriter` reads this
	/// field to decide which one actually gets serialized.
	let ansInfoTables: [[ANSEncSymbolInfo]]?
	private(set) var ansHistograms: [ANSEncodingHistogram]? = nil

	/// Prefix-only code; records `PREFIX_MAX_BITS` (enc_ans.cc:717-718).
	init(
		contextMap: [UInt8], prefixCodes: [PrefixCode],
		originalContextMap: [UInt8]? = nil
	) {
		self.init(
			contextMap: contextMap, prefixCodes: prefixCodes,
			originalContextMap: originalContextMap,
			uintConfigurations: nil, logAlphabetSize: PrefixCodeWriter.prefixMaxBits)
	}

	init(
		contextMap: [UInt8], prefixCodes: [PrefixCode],
		originalContextMap: [UInt8]? = nil,
		uintConfigurations: [HybridUintConfiguration]?, logAlphabetSize: Int
	) {
		self.contextMap = contextMap
		self.prefixCodes = prefixCodes
		self.originalContextMap = originalContextMap
		self.ansInfoTables = nil
		self.uintConfigurations = uintConfigurations
		self.logAlphabetSize = logAlphabetSize
	}

	init(
		contextMap: [UInt8], prefixCodes: [PrefixCode],
		originalContextMap: [UInt8]? = nil, ansHistograms: [ANSEncodingHistogram],
		uintConfigurations: [HybridUintConfiguration]? = nil,
		logAlphabetSize: Int
	) {
		precondition(!ansHistograms.isEmpty)
		self.contextMap = contextMap
		self.prefixCodes = prefixCodes
		self.originalContextMap = originalContextMap
		self.ansHistograms = ansHistograms
		self.uintConfigurations = uintConfigurations
		self.logAlphabetSize = logAlphabetSize
		self.ansInfoTables = ansHistograms.map { histogram in
			ANSInfoTable.build(
				distribution: histogram.normalizedCounts,
				alphabetSize: histogram.alphabetSize,
				logAlphaSize: logAlphabetSize)
		}
	}

	var contextCount: Int { contextMap.count }
	var prefixCodeCount: Int { prefixCodes.count }
	/// Contexts the decoder sees, which is the original space when this code
	/// was built by re-clustering.
	var transmittedContextCount: Int {
		originalContextMap?.count ?? contextMap.count
	}

	/// The stream's LZ77 header; nil writes `enabled = 0` (dec_ans.cc:304-315).
	var lz77: LZ77.Parameters? = nil
}
