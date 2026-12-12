import Foundation

/// Reader and rule checker for `Reference/decision-inventory.tsv` and
/// `Reference/decision-inventory-exempt.tsv`; `Reference/decision-inventory.md`
/// is the schema these rules implement.
///
/// Parsing never throws: every problem, including a malformed line, is
/// reported as a `Violation` so a test can list them all at once.
struct DecisionInventory {
	static let columns = [
		"id", "swift_file", "swift_symbol", "decision", "path", "upstream_function",
		"config", "classification", "verification", "evidence", "replacement", "notes",
	]
	static let exemptColumns = ["swift_file", "reason"]

	enum Classification: String, CaseIterable {
		case faithful
		case adapted
		case original
	}

	enum Verification: String, CaseIterable {
		case diffed
		case cited
	}

	enum EncodePath: String, CaseIterable {
		case pixel
		case jpeg
		case both
		case platform
	}

	/// One data line of the inventory, fields kept as written so that unknown
	/// values surface as violations rather than parse failures.
	struct Row {
		let line: Int
		let id: String
		let swiftFile: String
		let swiftSymbol: String
		let decision: String
		let path: String
		let upstreamFunction: String
		let config: String
		let classification: String
		let verification: String
		let evidence: String
		let replacement: String
		let notes: String
	}

	struct Exemption {
		let line: Int
		let swiftFile: String
		let reason: String
	}

	/// The schema's rules (`Reference/decision-inventory.md`), by number.
	enum Rule: CaseIterable {
		/// 1: header line differs from the schema's column list.
		case header
		/// 1: a line has the wrong number of fields, an empty field, or a carriage return.
		case shape
		/// 2: id doesn't match `^[A-Z]{2,4}-[0-9]{2,3}$`.
		case idFormat
		/// 2: id prefix is not the one `idPrefixes` assigns to the row's `swift_file`.
		case idPrefix
		/// 2: id repeated, or an exempt file listed twice.
		case duplicateId
		/// 3: `path`, `classification` or `verification` outside its listed values.
		case unknownValue
		/// 4: `upstream_function` and `config` are not `-` together, or are `-`
		/// on a row that isn't `original`.
		case upstream
		/// 5: `swift_symbol` or `decision` is `-`; `upstream_function` isn't
		/// `(lib|tools)/<path>:<Function>`; `evidence` lacks a `lib/…:<line>` or
		/// `tools/…:<line>` on a row with an upstream, is `-` on one, or cites a
		/// Swift source by line; `notes` cite a `.swift` file by line.
		case provenance
		/// 6: `adapted` row whose `notes` lacks its boundary/specification rationale.
		case adaptationRationale
		/// 7: row that isn't settled names no owner issue.
		case replacementRequired
		/// 7: `replacement` is neither `-` nor a comma list of ids in `replacementIssues`.
		case replacementIssue
		/// 8: `swift_file` (row or exemption), or a `Sources/` path in `evidence`,
		/// isn't an existing `Sources/…/*.swift` file.
		case swiftFile
		/// 8: `swift_symbol` is not declared in `swift_file`.
		case swiftSymbol
		/// 8: a `Tests/` path in `evidence` doesn't exist, or its line range runs
		/// past the file or holds no test or declaration.
		case testCitation
		/// 9: file both has rows and is listed as exempt.
		case coveredAndExempt
	}

	enum InventoryFile: String {
		case inventory = "decision-inventory.tsv"
		case exempt = "decision-inventory-exempt.tsv"
	}

	struct Violation: CustomStringConvertible {
		let rule: Rule
		let file: InventoryFile
		/// 1-based line in `file`, if the violation is about one line.
		let line: Int?
		let message: String

		var description: String {
			"\(rule) \(file.rawValue):\(line.map(String.init) ?? "-"): \(message)"
		}
	}

	/// Issues a row may name as the owner of its decision: an open replacement
	/// or the issue that accepted the decision. An issue filed for this audit
	/// is added here in the same change.
	static let replacementIssues: Set<String> = [
		"GER-3388", "GER-3389", "GER-3392", "GER-3404", "GER-3409", "GER-3617",
		"GER-3640", "GER-3703", "GER-3766", "GER-3835",
	]

	/// Id prefix for each inventoried source file. A new source file gets a
	/// new prefix here.
	static let idPrefixes: [String: String] = [
		"AC": "Sources/JXLEncoder/ACContext.swift",
		"AG": "Sources/JXLEncoder/ACGroupEncoder.swift",
		"AH": "Sources/JXLEncoder/ANSHistogramWriter.swift",
		"AN": "Sources/JXLEncoder/ANSCoder.swift",
		"APE": "Sources/JXLEncoderApple/ParallelEncoding.swift",
		"AQ": "Sources/JXLEncoder/AdaptiveQuantPipeline.swift",
		"AT": "Sources/JXLEncoder/ACTokenizer.swift",
		"AW": "Sources/JXLEncoder/ANSTokenWriter.swift",
		"BC": "Sources/JXLEncoder/JPEGBlockContextMap.swift",
		"BR": "Sources/JXLEncoder/BrotliEncoder.swift",
		"BW": "Sources/JXLEncoder/BitWriter.swift",
		"CO": "Sources/JXLEncoder/CoeffOrder.swift",
		"CS": "Sources/JXLEncoder/ChromaSubsampling.swift",
		"CT": "Sources/JXLEncoder/ContextTree.swift",
		"DCT": "Sources/JXLEncoder/DCT.swift",
		"DG": "Sources/JXLEncoder/DCGroupEncoder.swift",
		"DP": "Sources/JXLEncoder/DistanceParams.swift",
		"DPA": "Sources/JXLEncoderDispatch/DispatchParallelRunner.swift",
		"DPR": "Sources/JXLEncoder/DCPredictor.swift",
		"ENC": "Sources/JXLEncoder/Encoder.swift",
		"EW": "Sources/JXLEncoder/EntropyCodeWriter.swift",
		"FA": "Sources/JXLEncoder/FrameAssembly.swift",
		"FC": "Sources/JXLEncoder/Float16Coder.swift",
		"FM": "Sources/JXLEncoder/FastMath.swift",
		"GE": "Sources/JXLEncoder/Geometry.swift",
		"HC": "Sources/JXLEncoder/HistogramCluster.swift",
		"HT": "Sources/JXLEncoder/HuffmanTree.swift",
		"ICC": "Sources/JXLEncoder/ICCProfile.swift",
		"ICCC": "Sources/JXLEncoder/ICCCodec.swift",
		"ICE": "Sources/JXLEncoder/ICCColorEncoding.swift",
		"ICT": "Sources/JXLEncoder/ICCTransform.swift",
		"IH": "Sources/JXLEncoder/ImageHeader.swift",
		"JB": "Sources/JXLEncoder/JPEGReconstruction.swift",
		"JH": "Sources/JXLEncoder/JPEGHuffman.swift",
		"JO": "Sources/JXLEncoder/JPEGOrientation.swift",
		"JP": "Sources/JXLEncoder/JPEGParser.swift",
		"JR": "Sources/JXLEncoder/JPEGRecompression.swift",
		"JC": "Sources/JXLEncoder/JXLContainer.swift",
		"JF": "Sources/JXLEncoder/JPEGCfL.swift",
		"JT": "Sources/JXLEncoder/JPEGTranscode.swift",
		"LZ": "Sources/JXLEncoder/LZ77.swift",
		"PB": "Sources/JXLEncoder/PlaneBuffer.swift",
		"PC": "Sources/JXLEncoder/PrefixCodeWriter.swift",
		"PM": "Sources/JXLEncoder/PixelBlockEntropyModel.swift",
		"PR": "Sources/JXLEncoder/ParallelRunner.swift",
		"PX": "Sources/JXLEncoder/PixelBlockEntropyConsumers.swift",
		"PW": "Sources/JXLEncoder/ParallelWork.swift",
		"QM": "Sources/JXLEncoder/QuantMatrices.swift",
		"QR": "Sources/JXLEncoder/QuantizeRoundtrip.swift",
		"QW": "Sources/JXLEncoder/QuantMatrixWriter.swift",
		"QZ": "Sources/JXLEncoder/Quantizer.swift",
		"RE": "Sources/JXLEncoder/ReciprocalEstimate.swift",
		"SP": "Sources/JXLEncoder/StreamingPlan.swift",
		"SR": "Sources/JXLEncoder/SRGBTransfer.swift",
		"SW": "Sources/JXLEncoder/SectionWriter.swift",
		"TK": "Sources/JXLEncoder/Token.swift",
		"TL": "Sources/JXLEncoder/TreeLearner.swift",
		"XYB": "Sources/JXLEncoder/XYB.swift",
		"APL": "Sources/JXLEncoderApple/JXLEncoderApple.swift",
	]

	/// Rows that kept their id across an approved file relocation; every other
	/// row lives in the file its prefix names.
	static let relocatedIds = [
		"AC-07": "Sources/JXLEncoder/PixelBlockEntropyModel.swift"
	]

	let rows: [Row]
	let exemptions: [Exemption]
	/// Violations found while splitting lines and fields (`header`, `shape`).
	let parseViolations: [Violation]

	init(inventoryTSV: String, exemptTSV: String) {
		var violations: [Violation] = []
		let inventoryLines = Self.fieldLines(
			inventoryTSV, columns: Self.columns, file: .inventory, into: &violations)
		let exemptLines = Self.fieldLines(
			exemptTSV, columns: Self.exemptColumns, file: .exempt, into: &violations)
		rows = inventoryLines.map { line, f in
			Row(
				line: line, id: f[0], swiftFile: f[1], swiftSymbol: f[2],
				decision: f[3], path: f[4], upstreamFunction: f[5], config: f[6],
				classification: f[7], verification: f[8], evidence: f[9],
				replacement: f[10], notes: f[11])
		}
		exemptions = exemptLines.map { line, f in
			Exemption(line: line, swiftFile: f[0], reason: f[1])
		}
		parseViolations = violations
	}

	/// Data lines of `text` as (1-based line, fields). A mismatched header
	/// stops the file; a malformed line is reported and skipped. `\r\n` is a
	/// single `Character` in Swift, so line splitting and the carriage-return
	/// test work on `String` separators and unicode scalars.
	private static func fieldLines(
		_ text: String, columns: [String], file: InventoryFile,
		into violations: inout [Violation]
	) -> [(Int, [String])] {
		var lines = text.components(separatedBy: "\n")
		if lines.last == "" { lines.removeLast() }
		guard let header = lines.first,
			header.components(separatedBy: "\t") == columns
		else {
			violations.append(
				Violation(
					rule: .header, file: file, line: 1,
					message: "header must be \(columns.joined(separator: "\t"))"
				))
			return []
		}
		var result: [(Int, [String])] = []
		for (index, line) in lines.enumerated().dropFirst() {
			let number = index + 1
			let fields = line.components(separatedBy: "\t")
			let problem: String?
			if line.unicodeScalars.contains("\r") {
				problem = "carriage return"
			} else if fields.count != columns.count {
				problem = "\(fields.count) fields, expected \(columns.count)"
			} else if fields.contains("") {
				problem = "empty field"
			} else {
				problem = nil
			}
			if let problem {
				violations.append(
					Violation(
						rule: .shape, file: file, line: number,
						message: problem))
			} else {
				result.append((number, fields))
			}
		}
		return result
	}

	/// Only a source review settles a row; a fixture covers just its finite witness.
	static func isSettled(classification: Classification, verification: Verification) -> Bool {
		(classification == .faithful || classification == .adapted)
			&& verification == .diffed
	}

	/// Every rule violation except coverage. `source` returns a file's
	/// contents, or nil when it doesn't exist.
	func violations(source: (String) -> String?) -> [Violation] {
		var found: [Violation] = []
		func add(_ rule: Rule, _ row: Row, _ message: String) {
			found.append(
				Violation(
					rule: rule, file: .inventory, line: row.line,
					message: message))
		}

		var seenIds = Set<String>()
		for row in rows {
			if !Self.isValidId(row.id) {
				add(.idFormat, row, "id \(row.id)")
			} else if let prefix = row.id.components(separatedBy: "-").first {
				let expectedFile =
					Self.relocatedIds[row.id] ?? Self.idPrefixes[prefix]
				if expectedFile != row.swiftFile {
					add(
						.idPrefix, row,
						"prefix \(prefix) is not assigned to \(row.swiftFile)"
					)
				}
			}
			if !seenIds.insert(row.id).inserted {
				add(.duplicateId, row, "id \(row.id) repeated")
			}

			let classification = Classification(rawValue: row.classification)
			let verification = Verification(rawValue: row.verification)
			if EncodePath(rawValue: row.path) == nil {
				add(.unknownValue, row, "path \(row.path)")
			}
			if classification == nil {
				add(.unknownValue, row, "classification \(row.classification)")
			}
			if verification == nil {
				add(.unknownValue, row, "verification \(row.verification)")
			}

			let hasUpstream = row.upstreamFunction != "-"
			if hasUpstream != (row.config != "-") {
				add(
					.upstream, row,
					"upstream_function and config must be - together")
			}
			if !hasUpstream, let classification, classification != .original {
				add(.upstream, row, "only original rows may have no upstream")
			}

			checkProvenance(row, hasUpstream: hasUpstream, add: add)

			if classification == .adapted && row.notes == "-" {
				add(
					.adaptationRationale, row,
					"adapted rows need a boundary/specification rationale in notes"
				)
			}

			let issues = row.replacement.components(separatedBy: ",")
			let named = row.replacement == "-" ? [] : issues
			if !named.isEmpty && !named.allSatisfy(Self.replacementIssues.contains) {
				add(.replacementIssue, row, "replacement \(row.replacement)")
			}
			if let classification, let verification,
				!Self.isSettled(
					classification: classification, verification: verification),
				named.isEmpty
			{
				add(
					.replacementRequired, row,
					"unsettled \(classification.rawValue)/\(verification.rawValue) row must name an owner issue"
				)
			}

			if let text = checkSwiftFile(
				row.swiftFile, source: source,
				report: {
					add(.swiftFile, row, $0)
				}), !Self.declares(row.swiftSymbol, in: text)
			{
				add(
					.swiftSymbol, row,
					"\(row.swiftSymbol) is not declared in \(row.swiftFile)")
			}
			for token in Self.evidenceTokens(row)
			where token.hasPrefix("Sources/") && !token.contains(":") {
				_ = checkSwiftFile(token, source: source) {
					add(.swiftFile, row, $0)
				}
			}
			for token in Self.evidenceTokens(row) where token.hasPrefix("Tests/") {
				if let problem = Self.testCitationProblem(token, source: source) {
					add(.testCitation, row, problem)
				}
			}
		}

		var seenExempt = Set<String>()
		let covered = Set(rows.map(\.swiftFile))
		for exemption in exemptions {
			func addExempt(_ rule: Rule, _ message: String) {
				found.append(
					Violation(
						rule: rule, file: .exempt, line: exemption.line,
						message: message))
			}
			if !seenExempt.insert(exemption.swiftFile).inserted {
				addExempt(.duplicateId, "\(exemption.swiftFile) exempted twice")
			}
			if covered.contains(exemption.swiftFile) {
				addExempt(.coveredAndExempt, "\(exemption.swiftFile) also has rows")
			}
			_ = checkSwiftFile(exemption.swiftFile, source: source) {
				addExempt(.swiftFile, $0)
			}
		}
		return found
	}

	private static func isValidId(_ id: String) -> Bool {
		let parts = id.components(separatedBy: "-")
		guard parts.count == 2 else { return false }
		let letters = parts[0].unicodeScalars
		let digits = parts[1].unicodeScalars
		return (2...4).contains(letters.count)
			&& letters.allSatisfy { ("A"..."Z").contains($0) }
			&& (2...3).contains(digits.count)
			&& digits.allSatisfy { ("0"..."9").contains($0) }
	}

	private static func evidenceTokens(_ row: Row) -> [String] {
		row.evidence.components(separatedBy: " ").filter { !$0.isEmpty && $0 != "-" }
	}

	/// Whether `spec` is `<line>` or `<first>-<last>`.
	private static func isLineSpec(_ spec: some StringProtocol) -> Bool {
		let numbers = spec.components(separatedBy: "-")
		return (1...2).contains(numbers.count)
			&& numbers.allSatisfy {
				!$0.isEmpty
					&& $0.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
			}
	}

	/// Whether `text` holds `<file>.swift:<digit>`.
	static func citesSwiftLine(_ text: String) -> Bool {
		var rest = text[...]
		while let range = rest.range(of: ".swift:") {
			if rest[range.upperBound...].first?.isNumber == true { return true }
			rest = rest[range.upperBound...]
		}
		return false
	}

	/// Whether `token` is `lib/<path>:<line spec>` or `tools/<path>:<line spec>`.
	private static func isUpstreamLocation(_ token: String) -> Bool {
		guard token.hasPrefix("lib/") || token.hasPrefix("tools/"),
			let colon = token.lastIndex(of: ":")
		else { return false }
		return isLineSpec(token[token.index(after: colon)...])
	}

	private func checkProvenance(
		_ row: Row, hasUpstream: Bool, add: (Rule, Row, String) -> Void
	) {
		for (name, value) in [
			("swift_symbol", row.swiftSymbol), ("decision", row.decision),
		]
		where value == "-" {
			add(.provenance, row, "\(name) is -")
		}
		let tokens = Self.evidenceTokens(row)
		if hasUpstream && !tokens.contains(where: Self.isUpstreamLocation) {
			add(.provenance, row, "evidence lacks a lib/…:<line> or tools/…:<line>")
		}
		if row.evidence == "-" && hasUpstream {
			add(.provenance, row, "evidence is - on a row with an upstream")
		}
		for token in tokens where token.hasPrefix("Sources/") && token.contains(":") {
			add(.provenance, row, "\(token): cite Swift by swift_symbol, not by line")
		}
		if Self.citesSwiftLine(row.notes) {
			add(.provenance, row, "notes cite a .swift file by line; cite the symbol")
		}
		if hasUpstream {
			let parts = row.upstreamFunction.split(
				separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
			let wellFormed =
				parts.count == 2
				&& parts[1].unicodeScalars.first.map {
					$0 == "_" || ("a"..."z").contains($0)
						|| ("A"..."Z").contains($0)
				} == true
				&& (parts[0].hasPrefix("lib/") || parts[0].hasPrefix("tools/"))
				&& !parts[0].hasSuffix("/")
			if !wellFormed {
				add(
					.provenance, row,
					"upstream_function must be (lib|tools)/<path>:<Function>")
			}
		}
	}

	/// Why a `Tests/<file>` or `Tests/<file>:<line spec>` citation doesn't
	/// resolve, or nil when it does: the file exists and the range lies inside
	/// it and holds at least one line that starts a test or declaration.
	static func testCitationProblem(_ token: String, source: (String) -> String?)
		-> String?
	{
		let parts = token.split(
			separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
		let file = String(parts[0])
		guard let text = source(file) else { return "\(file) does not exist" }
		guard parts.count == 2 else { return nil }
		guard isLineSpec(parts[1]) else { return "\(token): malformed line range" }
		let bounds = parts[1].split(separator: "-").compactMap { Int($0) }
		let first = bounds[0]
		let last = bounds.last!
		let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
		guard 1 <= first, first <= last, last <= lines.count else {
			return "\(token): range is outside the file's \(lines.count) lines"
		}
		guard lines[(first - 1)..<last].contains(where: isTestDeclarationLine) else {
			return "\(token): range holds no test or declaration"
		}
		return nil
	}

	static let testDeclarationKeywords: Set<Substring> = [
		"func", "init", "struct", "enum", "class", "actor", "extension", "protocol",
		"typealias",
	]
	static let declarationModifiers: Set<Substring> = [
		"private", "fileprivate", "internal", "public", "static", "final", "mutating",
		"nonisolated", "override",
	]

	/// Whether `line` starts a `@Test`/`@Suite`, a function, initializer or
	/// type, or a `static let`/`static var`. Local `let`/`var` don't count.
	static func isTestDeclarationLine(_ line: Substring) -> Bool {
		let trimmed = line.drop { $0 == " " || $0 == "\t" }
		if trimmed.hasPrefix("@Test") || trimmed.hasPrefix("@Suite") { return true }
		var isStatic = false
		for word in trimmed.split(separator: " ") {
			if word.hasPrefix("@") { continue }
			let name = word.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
			if declarationModifiers.contains(name) {
				isStatic = isStatic || name == "static"
				continue
			}
			return testDeclarationKeywords.contains(name)
				|| (isStatic && (name == "let" || name == "var"))
		}
		return false
	}

	/// Reports a `file` that isn't an existing `.swift` file under `Sources/`;
	/// otherwise returns its contents.
	private func checkSwiftFile(
		_ file: String, source: (String) -> String?, report: (String) -> Void
	) -> String? {
		guard file.hasPrefix("Sources/") && file.hasSuffix(".swift") else {
			report("\(file) is not a .swift file under Sources/")
			return nil
		}
		guard let text = source(file) else {
			report("\(file) does not exist")
			return nil
		}
		return text
	}

	static let declarationKeywords: Set<Substring> = [
		"func", "var", "let", "case", "struct", "enum", "class", "actor", "extension",
		"typealias", "protocol",
	]
	/// Keywords whose declaration may name several members, `case a, b`.
	static let listKeywords: Set<Substring> = ["case", "var", "let"]

	/// Whether `source` declares `symbol`, written `Name(.Name)*` with optional
	/// argument labels `(label:…)`. The last name must follow a declaration
	/// keyword (or be `init(`); the other names and labels must appear as words.
	static func declares(_ symbol: String, in source: String) -> Bool {
		let parts = symbol.split(
			separator: "(", maxSplits: 1, omittingEmptySubsequences: false)
		let names = parts[0].split(separator: ".", omittingEmptySubsequences: false)
		var labels: [Substring] = []
		if parts.count == 2 {
			guard parts[1].hasSuffix(")") else { return false }
			labels = parts[1].dropLast().split(separator: ":").filter { $0 != "_" }
		}
		func isIdentifier(_ s: Substring) -> Bool {
			guard let first = s.unicodeScalars.first, !("0"..."9").contains(first)
			else { return false }
			return s.unicodeScalars.allSatisfy(isIdentifierScalar)
		}
		guard let member = names.last, (names + labels).allSatisfy(isIdentifier)
		else { return false }

		let words = Self.words(source)
		let present = Set(words.map(\.text))
		guard (names.dropLast() + labels).allSatisfy(present.contains) else { return false }
		if member == "init" {
			return words.contains { $0.text == "init" && "(<?!".contains($0.next) }
		}
		var previous: Substring = ""
		var declared = false
		var listKeyword: Substring = ""
		for word in words {
			if word.separator == .space && declarationKeywords.contains(previous) {
				declared = true
				listKeyword = previous
			} else {
				declared =
					word.separator == .comma && declared
					&& listKeywords.contains(listKeyword)
			}
			if declared && word.text == member { return true }
			previous = word.text
		}
		return false
	}

	private static func isIdentifierScalar(_ c: Unicode.Scalar) -> Bool {
		("a"..."z").contains(c) || ("A"..."Z").contains(c) || ("0"..."9").contains(c)
			|| c == "_"
	}

	enum Separator { case space, comma, other }

	/// Identifier words of `source`, each with what separates it from the
	/// previous word (whitespace, one comma, or anything else) and the
	/// character that follows it.
	private static func words(_ source: String) -> [(
		text: Substring, separator: Separator, next: Character
	)] {
		var result: [(text: Substring, separator: Separator, next: Character)] = []
		var index = source.startIndex
		var separator = Separator.other
		while index < source.endIndex {
			let c = source.unicodeScalars[index]
			if isIdentifierScalar(c) {
				let start = index
				while index < source.endIndex
					&& isIdentifierScalar(source.unicodeScalars[index])
				{
					index = source.unicodeScalars.index(after: index)
				}
				let next = index < source.endIndex ? source[index] : " "
				result.append((source[start..<index], separator, next))
				separator = .space
			} else {
				if c == "," && separator == .space {
					separator = .comma
				} else if !c.properties.isWhitespace {
					separator = .other
				}
				index = source.unicodeScalars.index(after: index)
			}
		}
		return result
	}

	/// The decision ids (`D-<n>`) `text` cites, ignoring ones inside a longer
	/// word such as a row id.
	static func citedDecisions(in text: String) -> Set<String> {
		var found = Set<String>()
		let scalars = Array(text.unicodeScalars)
		var index = 0
		while index + 2 < scalars.count {
			defer { index += 1 }
			guard scalars[index] == "D", scalars[index + 1] == "-",
				index == 0 || !isIdentifierScalar(scalars[index - 1])
			else { continue }
			let digits = scalars[(index + 2)...].prefix { ("0"..."9").contains($0) }
			let end = index + 2 + digits.count
			guard !digits.isEmpty,
				end == scalars.count || !isIdentifierScalar(scalars[end])
			else { continue }
			found.insert("D-" + String(String.UnicodeScalarView(digits)))
		}
		return found
	}

	/// The decision ids `Reference/decisions.md` records, one `## D-<n>:` heading each.
	static func recordedDecisions(in markdown: String) -> Set<String> {
		Set(
			markdown.split(separator: "\n").compactMap { line in
				guard line.hasPrefix("## D-"), let colon = line.firstIndex(of: ":")
				else { return nil }
				return String(
					line[line.index(line.startIndex, offsetBy: 3)..<colon])
			})
	}

	/// The files among `sourceFiles` that have neither a row nor an exemption.
	func uncovered(_ sourceFiles: [String]) -> [String] {
		let covered = Set(rows.map(\.swiftFile)).union(exemptions.map(\.swiftFile))
		return sourceFiles.filter { !covered.contains($0) }
	}
}

/// The package checkout, reached through `#filePath`; absent where the test
/// bundle runs away from the source tree (e.g. on a device).
enum PackageCheckout {
	static let root: URL = URL(fileURLWithPath: #filePath)
		.deletingLastPathComponent()
		.deletingLastPathComponent()
		.deletingLastPathComponent()

	static var isAvailable: Bool {
		fileExists("Package.swift")
	}

	static func read(_ relativePath: String) throws -> String {
		try String(
			contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
	}

	/// The file's contents, or nil when it doesn't exist.
	static func source(_ relativePath: String) -> String? {
		try? read(relativePath)
	}

	static func fileExists(_ relativePath: String) -> Bool {
		FileManager.default.fileExists(
			atPath: root.appendingPathComponent(relativePath).path)
	}

	/// Every `.swift` file under `Sources/`, as paths from the package root
	/// (`FileManager.enumerator(atPath:)` yields relative paths on Darwin and Linux).
	static func swiftSources() throws -> Set<String> {
		let sources = root.appendingPathComponent("Sources").path
		guard let walker = FileManager.default.enumerator(atPath: sources) else {
			throw CocoaError(.fileReadNoSuchFile)
		}
		var found = Set<String>()
		for case let path as String in walker where path.hasSuffix(".swift") {
			found.insert("Sources/" + path)
		}
		return found
	}
}

/// Source files partitioned by audit area, so coverage can be checked one
/// area at a time. Every file under `Sources/` belongs to exactly one group.
enum SourceGroup: String, CaseIterable {
	case entropy
	case pixel
	case jpeg
	case orchestration

	var files: [String] {
		switch self {
		case .entropy:
			return [
				"ANSCoder", "ANSHistogramWriter", "ANSTokenWriter", "BitWriter",
				"BrotliEncoder",
				"CoeffOrder",
				"EntropyCode", "EntropyCodeWriter", "EntropyDiagnostics",
				"HistogramCluster",
				"HuffmanTree", "LZ77", "PrefixCodeWriter", "SectionWriter",
				"Token",
			].map { "Sources/JXLEncoder/\($0).swift" }
		case .pixel:
			return [
				"ACContext", "ACGroupEncoder", "ACTokenizer",
				"AdaptiveQuantPipeline",
				"ChromaSubsampling", "ContextTree", "DCGroupEncoder", "DCPredictor",
				"DCT",
				"DistanceParams", "FastMath", "Float16Coder", "Geometry",
				"ImageHeader", "PlaneBuffer",
				"QuantMatrices", "QuantMatrixWriter", "QuantizeRoundtrip",
				"Quantizer",
				"PixelBlockEntropyConsumers", "PixelBlockEntropyModel",
				"ReciprocalEstimate", "SRGBTransfer", "TreeLearner", "XYB",
			].map { "Sources/JXLEncoder/\($0).swift" }
		case .jpeg:
			return [
				"JPEGCfL", "JPEGBlockContextMap", "JPEGHuffman", "JPEGOrientation",
				"JPEGParser", "JPEGReconstruction",
				"JPEGRecompression", "JPEGTranscode", "JXLContainer", "ICCProfile",
				"ICCCodec", "ICCColorEncoding", "ICCTransform",
			].map { "Sources/JXLEncoder/\($0).swift" }
		case .orchestration:
			return [
				"Sources/JXLEncoder/Encoder.swift",
				"Sources/JXLEncoder/EncoderError.swift",
				"Sources/JXLEncoder/FrameAssembly.swift",
				"Sources/JXLEncoder/ParallelRunner.swift",
				"Sources/JXLEncoder/ParallelWork.swift",
				"Sources/JXLEncoder/StreamingPlan.swift",
				"Sources/JXLEncoderApple/JXLEncoderApple.swift",
				"Sources/JXLEncoderApple/ParallelEncoding.swift",
				"Sources/JXLEncoderDispatch/DispatchParallelRunner.swift",
				"Sources/jxlbench/main.swift",
				"Sources/jxlencode/main.swift",
			]
		}
	}
}
