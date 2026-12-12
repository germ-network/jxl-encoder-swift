import Foundation
import Testing

/// Every production encoder decision is recorded in
/// `Reference/decision-inventory.tsv` with its upstream libjxl source and
/// classification, and every row that still needs work names its owner: an
/// open replacement or the issue that accepted it.
@Suite("Decision inventory")
struct DecisionInventoryTests {
	typealias Rule = DecisionInventory.Rule

	static let header = DecisionInventory.columns.joined(separator: "\t")
	static let exemptHeader = DecisionInventory.exemptColumns.joined(separator: "\t")
	static let exemptFile = "Sources/jxlbench/main.swift"
	static let existing = Set(DecisionInventory.idPrefixes.values).union([exemptFile])
	/// Declares every symbol the rows below name.
	static let stubSource = """
		struct ANSCoder { func encode() {} }
		enum PixelBlockEntropyModel { static func compute() {} }
		"""
	static let testFile = "Tests/JXLEncoderTests/XYBTests.swift"
	/// Line 3 starts a test; lines 4 and 5 are its body.
	static let testStubSource = """
		import Testing
		struct XYBTests {
			@Test func matches() {
				let x = 1
				#expect(x == 1)
			}
		}
		"""

	/// A valid, settled `faithful`/`diffed` row; tests override single fields.
	static func row(_ overrides: [String: String] = [:]) -> String {
		var fields: [String: String] = [
			"id": "AN-01",
			"swift_file": "Sources/JXLEncoder/ANSCoder.swift",
			"swift_symbol": "ANSCoder.encode",
			"decision": "rANS state update",
			"path": "both",
			"upstream_function": "lib/jxl/enc_ans.h:ANSCoder::PutSymbol",
			"config": "-e 4 kCheetah",
			"classification": "faithful",
			"verification": "diffed",
			"evidence": "lib/jxl/enc_ans.h:40",
			"replacement": "-",
			"notes": "-",
		]
		fields.merge(overrides) { _, new in new }
		return DecisionInventory.columns.map { fields[$0]! }.joined(separator: "\t")
	}

	static func merged(_ base: [String: String], _ extra: [String: String]) -> [String: String]
	{
		base.merging(extra) { _, new in new }
	}

	static func check(
		_ lines: [String], exempt: [String] = [], header: String = header,
		exemptHeader: String = exemptHeader,
		source: (String) -> String? = {
			$0 == testFile ? testStubSource : existing.contains($0) ? stubSource : nil
		}
	) -> [DecisionInventory.Violation] {
		let inventory = DecisionInventory(
			inventoryTSV: ([header] + lines).joined(separator: "\n") + "\n",
			exemptTSV: ([exemptHeader] + exempt).joined(separator: "\n") + "\n")
		return inventory.parseViolations + inventory.violations(source: source)
	}

	static func rules(_ lines: [String], exempt: [String] = []) -> Set<Rule> {
		Set(check(lines, exempt: exempt).map(\.rule))
	}

	static func rules(_ overrides: [String: String]) -> Set<Rule> {
		rules([row(overrides)])
	}

	// MARK: The checker enforces the schema

	@Test("a well-formed row has no violations")
	func acceptsWellFormedRow() {
		#expect(Self.check([Self.row()]).isEmpty)
		#expect(Self.check([Self.row()], exempt: ["\(Self.exemptFile)\ttooling"]).isEmpty)
	}

	@Test("both headers must list the schema's columns in order")
	func rejectsWrongHeader() {
		let swapped = Self.header.replacingOccurrences(
			of: "id\tswift_file", with: "swift_file\tid")
		#expect(Self.check([Self.row()], header: swapped).map(\.rule).contains(.header))
		let badExempt = Self.check([Self.row()], exemptHeader: "file\treason")
		#expect(badExempt.contains { $0.rule == .header && $0.file == .exempt })
	}

	@Test("every line has the schema's field count, no empty field and no CR")
	func rejectsMalformedLines() {
		let fields = Self.row().split(separator: "\t", omittingEmptySubsequences: false)
		let short = fields.dropLast().joined(separator: "\t")
		let long = (fields + ["extra"]).joined(separator: "\t")
		for line in [short, long, Self.row(["notes": ""]), Self.row() + "\r"] {
			#expect(Self.rules([line]).contains(.shape), "\(line.debugDescription)")
		}
		for exempt in [
			Self.exemptFile, "\(Self.exemptFile)\t", "a\tb\tc",
			"\(Self.exemptFile)\ttooling\r",
		] {
			let violations = Self.check([Self.row()], exempt: [exempt])
			#expect(
				violations.contains { $0.rule == .shape && $0.file == .exempt },
				"\(exempt)")
		}
	}

	@Test("only one blank trailing line is allowed")
	func rejectsExtraTrailingBlankLines() {
		let inventory = DecisionInventory(
			inventoryTSV: Self.header + "\n" + Self.row() + "\n\n",
			exemptTSV: Self.exemptHeader + "\n")
		#expect(inventory.parseViolations.map(\.rule).contains(.shape))
	}

	@Test("ids match ^[A-Z]{2,4}-[0-9]{2,3}$")
	func rejectsMalformedIds() {
		for bad in [
			"an-01", "AN-1", "AN-1234", "A-01", "ABCDE-01", "AN-01x", "xAN-01", "AN01",
		] {
			#expect(Self.rules(["id": bad]).contains(.idFormat), "\(bad)")
		}
		#expect(Self.check([Self.row(["id": "AN-123"])]).isEmpty)
	}

	@Test("ids are unique")
	func rejectsDuplicateIds() {
		#expect(Self.rules([Self.row(), Self.row()]).contains(.duplicateId))
	}

	@Test("an id's prefix is the one assigned to its swift_file")
	func rejectsIdPrefixOfAnotherFile() {
		#expect(Self.rules(["id": "HC-01"]).contains(.idPrefix))
		#expect(Self.rules(["id": "ZZ-01"]).contains(.idPrefix))
	}

	@Test("AC-07 retains its identity at the single approved model-file relocation")
	func acceptsOnlyAC07ModelRelocation() {
		let modelFile = "Sources/JXLEncoder/PixelBlockEntropyModel.swift"
		let relocated = [
			"id": "AC-07", "swift_file": modelFile,
			"swift_symbol": "PixelBlockEntropyModel.compute",
		]
		#expect(DecisionInventory.relocatedIds.count == 1)
		#expect(Self.check([Self.row(relocated)]).isEmpty)
		#expect(Self.rules(["id": "AC-03", "swift_file": modelFile]).contains(.idPrefix))
		for file in ["ACContext.swift", "JPEGBlockContextMap.swift"] {
			let moved = ["id": "AC-07", "swift_file": "Sources/JXLEncoder/\(file)"]
			#expect(Self.rules(moved).contains(.idPrefix), "\(file)")
		}
		#expect(
			Self.check([Self.row(relocated), Self.row(relocated)]).contains {
				$0.rule == .duplicateId
			})
		#expect(Self.check([Self.row(Self.merged(relocated, ["id": "PM-02"]))]).isEmpty)
	}

	@Test("path, classification and verification take only listed values")
	func rejectsUnknownValues() {
		for field in ["path", "classification", "verification"] {
			#expect(Self.rules([field: "maybe"]).contains(.unknownValue), "\(field)")
		}
		#expect(Self.rules(["path": "static"]).contains(.unknownValue))
	}

	@Test("classification and verification values with no rows are gone")
	func rejectsRemovedValues() {
		let tiny = ["classification": "inherited-tiny", "replacement": "GER-3389"]
		#expect(Self.rules(tiny).contains(.unknownValue))
		#expect(Self.rules(["verification": "assumed"]).contains(.unknownValue))
		#expect(Self.rules(["swift_symbol": "(absent)"]).contains(.swiftSymbol))
	}

	static let noUpstream = ["upstream_function": "-", "config": "-", "evidence": "-"]
	static let original = merged(
		noUpstream, ["classification": "original", "replacement": "GER-3389"])

	@Test("upstream_function and config are - together, and - only on original rows")
	func checksUpstream() {
		#expect(Self.rules(["upstream_function": "-"]).contains(.upstream))
		#expect(Self.rules(["config": "-"]).contains(.upstream))
		#expect(Self.rules(Self.noUpstream).contains(.upstream))
		#expect(Self.check([Self.row(Self.original)]).isEmpty)
		let dangling = Self.merged(
			Self.original, ["upstream_function": "lib/jxl/enc_ans.cc:X"])
		#expect(Self.rules(dangling).contains(.upstream))
	}

	@Test("every row traces to upstream locations, and to Swift only by symbol")
	func rejectsMissingProvenance() {
		let cases: [[String: String]] = [
			["swift_symbol": "-"],
			["decision": "-"],
			["evidence": "-"],
			["evidence": "Tests/JXLEncoderTests/ANSCoderTests.swift"],
			["evidence": "lib/jxl/enc_ans.h"],
			["evidence": "lib/jxl/enc_ans.h:x"],
			["evidence": "lib/jxl/enc_ans.h:40 Sources/JXLEncoder/ANSCoder.swift:12"],
			["upstream_function": "PutSymbol"],
			["upstream_function": "lib/jxl/enc_ans.h"],
			["upstream_function": "src/enc_ans.h:PutSymbol"],
			["upstream_function": "lib/jxl/enc_ans.cc:915-987"],
			["notes": "kept in order (ANSCoder.swift:12)"],
			["notes": "see Tests/JXLEncoderTests/ANSCoderTests.swift:3-9"],
			Self.merged(
				Self.original, ["evidence": "Sources/JXLEncoder/ANSCoder.swift:12"]),
		]
		for overrides in cases {
			#expect(Self.rules(overrides).contains(.provenance), "\(overrides)")
		}
		let symbolNotes =
			"enc_ans.cc:12, kept by ANSCoder.encode in ANSCoder.swift: see AN-02"
		#expect(Self.check([Self.row(["notes": symbolNotes])]).isEmpty)
		for evidence in [
			"tools/cjxl_main.cc:900",
			"lib/jxl/enc_ans.cc:84-165 Sources/JXLEncoder/XYB.swift Tests/JXLEncoderTests/XYBTests.swift:3-5",
		] {
			let fields = [
				"upstream_function": "tools/cjxl_main.cc:ProcessFlags",
				"evidence": evidence,
			]
			#expect(Self.check([Self.row(fields)]).isEmpty, "\(evidence)")
		}
	}

	@Test("swift_symbol is declared in swift_file")
	func rejectsSymbolMissingFromFile() {
		let source = """
			struct Coder {
				init?(validating bytes: [UInt8]) {}
				func encode(data: Data, distance: Float) {}
				static let table = [1]
				case first, second
			}
			// func.ghost and shadow are words, not declarations
			"""
		for symbol in [
			"Coder.encode", "Coder.encode(data:distance:)", "Coder.init(validating:)",
			"Coder.table", "Coder.first", "Coder.second", "Coder",
		] {
			#expect(DecisionInventory.declares(symbol, in: source), "\(symbol)")
		}
		for symbol in [
			"Coder.decode", "Other.encode", "Coder.encode(stream:)", "Coder.shadow",
			"Coder.ghost", "Coder.distance", "Coder.", "Coder.encode(data:",
			"Coder.init(bytes:)x",
		] {
			#expect(!DecisionInventory.declares(symbol, in: source), "\(symbol)")
		}
		#expect(Self.rules(["swift_symbol": "ANSCoder.decode"]).contains(.swiftSymbol))
		#expect(
			Self.rules(["swift_symbol": "PixelBlockEntropyModel.compute"]).isEmpty)
	}

	@Test("adapted rows carry their boundary or specification rationale in notes")
	func rejectsAdaptedWithoutRationale() {
		#expect(Self.rules(["classification": "adapted"]).contains(.adaptationRationale))
		let argued = [
			"classification": "adapted",
			"notes":
				"Swift division retains the source integer operation; no output delta is expected.",
		]
		#expect(Self.check([Self.row(argued)]).isEmpty)
	}

	struct SettledCase: CustomTestStringConvertible, Sendable {
		let classification: DecisionInventory.Classification
		let verification: DecisionInventory.Verification
		var testDescription: String {
			"\(classification.rawValue)/\(verification.rawValue)"
		}

		/// The schema's rule, written out independently of the checker.
		var settled: Bool {
			switch (classification, verification) {
			case (.faithful, .diffed), (.adapted, .diffed): return true
			default: return false
			}
		}
	}

	static let settledCases = DecisionInventory.Classification.allCases.flatMap { c in
		DecisionInventory.Verification.allCases.map {
			SettledCase(classification: c, verification: $0)
		}
	}

	@Test(
		"every unsettled row names an owner, and any one accepted issue suffices",
		arguments: settledCases)
	func requiresReplacementUnlessSettled(_ settledCase: SettledCase) {
		#expect(
			DecisionInventory.isSettled(
				classification: settledCase.classification,
				verification: settledCase.verification)
				== settledCase.settled)
		var fields = [
			"classification": settledCase.classification.rawValue,
			"verification": settledCase.verification.rawValue,
			"notes": "argument",
		]
		#expect(Self.rules(fields).contains(.replacementRequired) == !settledCase.settled)
		for owner in DecisionInventory.replacementIssues.sorted() + ["GER-3389,GER-3617"] {
			fields["replacement"] = owner
			#expect(Self.check([Self.row(fields)]).isEmpty, "\(owner)")
		}
	}

	@Test("replacement is - or a comma list of agreed replacement issues")
	func rejectsUnknownReplacementIssues() {
		let deviation = ["classification": "original"]
		for bad in [
			"3386", "GER-", "GER-3389;GER-3392", "GER-3389, GER-3392", "GER-3391",
			"GER-1", "GER-3386", "GER-3418", "GER-3419", "GER-3389,GER-3386",
		] {
			let fields = Self.merged(deviation, ["replacement": bad])
			#expect(Self.rules(fields).contains(.replacementIssue), "\(bad)")
		}
		let list = Self.merged(deviation, ["replacement": "GER-3389,GER-3617"])
		#expect(Self.check([Self.row(list)]).isEmpty)
	}

	@Test("Tests/ evidence names an existing file, and a range lands on a test or declaration")
	func rejectsUnresolvedTestCitations() {
		for cite in [
			"Tests/JXLEncoderTests/Gone.swift", "Tests/JXLEncoderTests/Gone.swift:1",
			"\(Self.testFile):4-5", "\(Self.testFile):6-9", "\(Self.testFile):0-3",
			"\(Self.testFile):5-3", "\(Self.testFile):x",
		] {
			let evidence = "lib/jxl/enc_ans.h:40 \(cite)"
			#expect(Self.rules(["evidence": evidence]) == [.testCitation], "\(cite)")
		}
		for cite in [
			Self.testFile, "\(Self.testFile):3", "\(Self.testFile):2-4",
			"\(Self.testFile):1-7",
		] {
			let evidence = "lib/jxl/enc_ans.h:40 \(cite)"
			#expect(Self.check([Self.row(["evidence": evidence])]).isEmpty, "\(cite)")
		}
		for line in [
			"\t@Test(\"name\")", "\tprivate static func f()", "init(x: Int) {",
			"\tstatic let table = [", "@MainActor struct S {", "extension T {",
		] {
			#expect(DecisionInventory.isTestDeclarationLine(line[...]), "\(line)")
		}
		for line in ["\t\tlet x = 1", "\tvar y = 2", "\t#expect(f())", "", "// func"] {
			#expect(!DecisionInventory.isTestDeclarationLine(line[...]), "\(line)")
		}
	}

	@Test("swift_file and Sources/ evidence paths are existing .swift files under Sources/")
	func rejectsBadSwiftFile() {
		for bad in [
			"Package.swift", "Reference/tools/gencodes.cc",
			"Sources/JXLEncoder/Notes.txt",
		] {
			let violations = Self.check(
				[Self.row(["swift_file": bad])], source: { _ in Self.stubSource })
			#expect(violations.map(\.rule).contains(.swiftFile), "\(bad)")
		}
		let gone = "Sources/JXLEncoder/Gone.swift"
		#expect(Self.rules(["swift_file": gone]).contains(.swiftFile))
		#expect(
			Self.rules(["evidence": "lib/jxl/enc_ans.h:40 \(gone)"]).contains(
				.swiftFile))
		let notSwift = Self.check(
			[Self.row()], exempt: ["Package.swift\tmanifest"],
			source: { _ in Self.stubSource })
		#expect(notSwift.contains { $0.rule == .swiftFile && $0.file == .exempt })
		let violations = Self.check([], exempt: ["\(gone)\tgone"])
		#expect(violations.contains { $0.rule == .swiftFile && $0.file == .exempt })
	}

	@Test("a file is listed once: inventoried or exempt")
	func rejectsFileBothCoveredAndExempt() {
		let twice = Array(repeating: "\(Self.exemptFile)\ttooling", count: 2)
		#expect(Self.rules([Self.row()], exempt: twice).contains(.duplicateId))
		let exempt = ["Sources/JXLEncoder/ANSCoder.swift\tno decisions"]
		#expect(Self.rules([Self.row()], exempt: exempt).contains(.coveredAndExempt))
	}

	@Test("coverage counts rows and exemptions")
	func reportsUncoveredFiles() {
		let inventory = DecisionInventory(
			inventoryTSV: Self.header + "\n" + Self.row() + "\n",
			exemptTSV: Self.exemptHeader
				+ "\nSources/JXLEncoder/Token.swift\tno decisions\n")
		let files = [
			"Sources/JXLEncoder/ANSCoder.swift", "Sources/JXLEncoder/Token.swift",
			"Sources/JXLEncoder/XYB.swift",
		]
		#expect(inventory.uncovered(files) == ["Sources/JXLEncoder/XYB.swift"])
	}

	// MARK: The committed inventory satisfies the schema

	#if os(Linux) || os(macOS)
		/// Fails loudly where CI runs, so the checkout-gated tests below can't
		/// skip silently there.
		@Test("the package checkout is reachable through #filePath")
		func checkoutIsReachable() {
			#expect(PackageCheckout.isAvailable)
			#expect(PackageCheckout.fileExists("Package.swift"))
			#expect(!PackageCheckout.fileExists("Sources/JXLEncoder/Nope.swift"))
		}
	#endif

	static func committed() throws -> DecisionInventory {
		DecisionInventory(
			inventoryTSV: try PackageCheckout.read("Reference/decision-inventory.tsv"),
			exemptTSV: try PackageCheckout.read(
				"Reference/decision-inventory-exempt.tsv"))
	}

	@Test(
		"selected JPEG container decisions retain their inventory identity and scope",
		.enabled(if: PackageCheckout.isAvailable))
	func selectedJPEGContainerDecisionsRemainInventoried() throws {
		let rows = try Self.committed().rows
		let enc24 = try #require(rows.first { $0.id == "ENC-24" })
		#expect(enc24.swiftFile == "Sources/JXLEncoder/Encoder.swift")
		#expect(enc24.swiftSymbol == "Encoder.encodeJPEG")
		#expect(enc24.path == "jpeg")
		#expect(enc24.classification == "adapted")
		#expect(enc24.verification == "diffed")
		#expect(enc24.replacement == "-")

		let enc23 = try #require(rows.first { $0.id == "ENC-23" })
		#expect(enc23.classification == "faithful")
		#expect(enc23.verification == "diffed")
		#expect(enc23.replacement == "-")

		for id in ["JR-03", "JR-04"] {
			let row = try #require(rows.first { $0.id == id })
			#expect(row.swiftSymbol == "Encoder.recompressJPEG")
			#expect(row.path == "jpeg")
			#expect(row.classification == "faithful")
			#expect(row.verification == "diffed")
			#expect(row.config.contains("-e 4 -j 1 --container=0"))
			#expect(row.config.contains("default reconstruction=1"))
			#expect(row.replacement == "-")
		}
	}

	@Test(
		"the committed inventory satisfies every rule",
		.enabled(if: PackageCheckout.isAvailable))
	func committedInventorySatisfiesRules() throws {
		let inventory = try Self.committed()
		let violations =
			inventory.parseViolations
			+ inventory.violations(source: PackageCheckout.source)
		#expect(
			violations.isEmpty,
			"\(violations.map(\.description).joined(separator: "\n"))")
	}

	@Test("decision ids are found as whole words and read from headings")
	func findsDecisionIds() {
		let cited = DecisionInventory.citedDecisions(
			in: "D-2; (D-62 R-5) DG-10 AD-7 D-x D-13a D-43")
		#expect(cited == ["D-2", "D-62", "D-43"])
		let recorded = DecisionInventory.recordedDecisions(
			in: "# Title\n\n## D-2: one\ntext D-9\n## D-62: two\n### D-5: no\n")
		#expect(recorded == ["D-2", "D-62"])
	}

	@Test(
		"every decision the inventory cites is recorded in Reference/decisions.md",
		.enabled(if: PackageCheckout.isAvailable))
	func citedDecisionsAreRecorded() throws {
		let cited = DecisionInventory.citedDecisions(
			in: try PackageCheckout.read("Reference/decision-inventory.tsv"))
		let recorded = DecisionInventory.recordedDecisions(
			in: try PackageCheckout.read("Reference/decisions.md"))
		#expect(!cited.isEmpty)
		#expect(
			cited.subtracting(recorded).isEmpty,
			"\(cited.subtracting(recorded).sorted())")
	}

	@Test(
		"every non-exempt source file has an id prefix",
		.enabled(if: PackageCheckout.isAvailable))
	func idPrefixesCoverEveryInventoriedFile() throws {
		let exempt = try Self.committed().exemptions.map(\.swiftFile)
		let inventoried = try PackageCheckout.swiftSources().subtracting(exempt)
		#expect(Set(DecisionInventory.idPrefixes.values) == inventoried)
		#expect(DecisionInventory.idPrefixes.count == inventoried.count)
	}

	@Test(
		"every source file belongs to exactly one audit group",
		.enabled(if: PackageCheckout.isAvailable))
	func everySourceFileHasOneGroup() throws {
		let grouped = SourceGroup.allCases.flatMap(\.files)
		#expect(grouped.count == Set(grouped).count)
		let sources = try PackageCheckout.swiftSources()
		#expect(Set(grouped) == sources)
	}

	static func expectCovered(_ group: SourceGroup) throws {
		let uncovered = try committed().uncovered(group.files)
		#expect(uncovered.isEmpty, "no rows or exemption: \(uncovered)")
	}

	@Test(
		"every entropy-coding file has a row or an exemption",
		.enabled(if: PackageCheckout.isAvailable))
	func entropyGroupIsCovered() throws { try Self.expectCovered(.entropy) }

	@Test(
		"every pixel-path file has a row or an exemption",
		.enabled(if: PackageCheckout.isAvailable))
	func pixelGroupIsCovered() throws { try Self.expectCovered(.pixel) }

	@Test(
		"every JPEG-path file has a row or an exemption",
		.enabled(if: PackageCheckout.isAvailable))
	func jpegGroupIsCovered() throws { try Self.expectCovered(.jpeg) }

	@Test(
		"every orchestration and platform file has a row or an exemption",
		.enabled(if: PackageCheckout.isAvailable))
	func orchestrationGroupIsCovered() throws { try Self.expectCovered(.orchestration) }
}
