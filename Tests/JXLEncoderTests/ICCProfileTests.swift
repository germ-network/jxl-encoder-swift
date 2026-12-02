import Testing

@testable import JXLEncoder

/// The admitted family is every matrix/TRC or Gray kTRC profile, or SDR cicp
/// profile, that skcms and libjxl's CMS both accept without evaluating a
/// lookup table; everything else declines with a named reason.
@Suite("ICCProfile")
struct ICCProfileTests {
	/// Lays out an ICC profile from a header and tag list. The default is the
	/// committed Display P3 profile's header and colour tags, so each test
	/// changes one property of an admitted profile.
	struct Builder {
		var header: [UInt8]
		var tags: [(signature: String, data: [UInt8])]

		init() {
			let srgb = Self.rawPara(3, [0x2_6666, 0xF2A7, 0x0D59, 0x13D0, 0x0A5B])
			tags = [
				("wtpt", Self.rawXYZ(0xF6D5, 0x1_0000, 0xD32C)),
				("rXYZ", Self.rawXYZ(0x83DF, 0x3DBF, -0x45)),
				("gXYZ", Self.rawXYZ(0x4ABF, 0xB137, 0x0AB9)),
				("bXYZ", Self.rawXYZ(0x2838, 0x110B, 0xC8B9)),
				("rTRC", srgb), ("gTRC", srgb), ("bTRC", srgb),
				(
					"chad",
					Self.sf32([
						0x1_0C42, 0x05DE, -0x0CDA, 0x0793, 0xFD90, -0x045E,
						-0x025D, 0x03DC,
						0xC06E,
					])
				),
			]
			header = [UInt8](repeating: 0, count: 128)
			setHeader(8, [4, 0x40, 0, 0])
			setHeader(12, Self.ascii("mntr") + Self.ascii("RGB ") + Self.ascii("XYZ "))
			setHeader(36, Self.ascii("acsp"))
			setHeader(68, Self.rawXYZ(0xF6D6, 0x1_0000, 0xD32D).suffix(12))
		}

		var bytes: [UInt8] {
			let tableEnd = 132 + 12 * tags.count
			var table: [UInt8] = Self.be32(UInt32(tags.count))
			var data: [UInt8] = []
			for tag in tags {
				table +=
					Self.ascii(tag.signature)
					+ Self.be32(UInt32(tableEnd + data.count))
					+ Self.be32(UInt32(tag.data.count))
				data += tag.data
			}
			var bytes: [UInt8] = Self.be32(UInt32(tableEnd + data.count))
			bytes += header.dropFirst(4)
			bytes += table
			bytes += data
			return bytes
		}

		mutating func setHeader(_ offset: Int, _ value: some Collection<UInt8>) {
			header.replaceSubrange(offset..<offset + value.count, with: value)
		}

		mutating func setTag(_ signature: String, _ data: [UInt8]) {
			removeTag(signature)
			tags.append((signature, data))
		}

		mutating func removeTag(_ signature: String) {
			tags.removeAll { $0.signature == signature }
		}

		mutating func setTRCs(_ data: [UInt8]) {
			for signature in ["rTRC", "gTRC", "bTRC"] { setTag(signature, data) }
		}

		static func ascii(_ text: String) -> [UInt8] { Array(text.utf8) }

		static func be32(_ value: UInt32) -> [UInt8] {
			[24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
		}

		static func rawFixed(_ values: [Int32]) -> [UInt8] {
			values.flatMap { be32(UInt32(bitPattern: $0)) }
		}

		static func fixed(_ values: [Double]) -> [UInt8] {
			rawFixed(values.map { Int32(($0 * 65536).rounded()) })
		}

		static func rawXYZ(_ x: Int32, _ y: Int32, _ z: Int32) -> [UInt8] {
			ascii("XYZ ") + [0, 0, 0, 0] + rawFixed([x, y, z])
		}

		static func xyz(_ x: Double, _ y: Double, _ z: Double) -> [UInt8] {
			ascii("XYZ ") + [0, 0, 0, 0] + fixed([x, y, z])
		}

		static func rawPara(_ type: UInt8, _ parameters: [Int32]) -> [UInt8] {
			ascii("para") + [0, 0, 0, 0, 0, type, 0, 0] + rawFixed(parameters)
		}

		static func para(_ type: UInt8, _ parameters: [Double]) -> [UInt8] {
			rawPara(type, parameters.map { Int32(($0 * 65536).rounded()) })
		}

		/// A 'curv' tag: no entries, one u8.8 gamma, or a table of u16 samples.
		static func curv(_ entries: [UInt16]) -> [UInt8] {
			ascii("curv") + [0, 0, 0, 0] + be32(UInt32(entries.count))
				+ entries.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
		}

		static func cicp(
			_ primaries: UInt8, _ transfer: UInt8, matrix: UInt8 = 0,
			fullRange: UInt8 = 1
		) -> [UInt8] {
			ascii("cicp") + [0, 0, 0, 0, primaries, transfer, matrix, fullRange]
		}

		/// A 'GRAY' profile whose only tone tag is `kTRC`, keeping 'wtpt' and 'chad'.
		static func gray(kTRC: [UInt8]) -> Builder {
			var profile = Builder()
			profile.setHeader(16, ascii("GRAY"))
			for name in ["rXYZ", "gXYZ", "bXYZ", "rTRC", "gTRC", "bTRC"] {
				profile.removeTag(name)
			}
			profile.setTag("kTRC", kTRC)
			return profile
		}

		static func sf32(_ values: [Int32]) -> [UInt8] {
			ascii("sf32") + [0, 0, 0, 0] + rawFixed(values)
		}

		static let identityCHAD = sf32([0x1_0000, 0, 0, 0, 0x1_0000, 0, 0, 0, 0x1_0000])
	}

	static func signature(_ text: String) -> UInt32 {
		text.utf8.reduce(0) { $0 << 8 | UInt32($1) }
	}

	static func expectAccepted(
		_ bytes: [UInt8], sourceLocation: SourceLocation = #_sourceLocation
	) {
		#expect(
			(try? ICCProfile(validating: bytes))?.bytes == bytes,
			sourceLocation: sourceLocation)
	}

	static func expectRejected(
		_ bytes: [UInt8], _ rejection: ICCProfile.Rejection,
		sourceLocation: SourceLocation = #_sourceLocation
	) {
		#expect(throws: rejection, sourceLocation: sourceLocation) {
			try ICCProfile(validating: bytes)
		}
	}

	/// A builder with an identity 'chad', so its unadapted white point and
	/// primaries are exactly its 'wtpt' and colorant chromaticities.
	static func identityAdapted() -> Builder {
		var profile = Builder()
		profile.setTag("chad", Builder.identityCHAD)
		expectAccepted(profile.bytes)
		return profile
	}

	@Test("the committed Display P3 profile is admitted")
	func displayP3Accepted() throws {
		let embedded = try #require(
			try JPEGParser.parse(JPEGParserTests.fixture("display_p3_profile"))
				.iccProfile)
		Self.expectAccepted(embedded)
		Self.expectAccepted(Builder().bytes)
	}

	@Test("'para' TRC types 0 through 4 are admitted")
	func paraTypesZeroThroughFourAccepted() {
		let curves: [(UInt8, [Double])] = [
			(0, [2.2]), (1, [2.2, 1, 0]), (2, [2.2, 1, 0, 0]),
			(3, [2.4, 0.9479, 0.0521, 0.0774, 0.0405]),
			(4, [2.4, 0.9479, 0.0521, 0.0774, 0.0405, 0, 0]),
		]
		for (type, parameters) in curves {
			var profile = Builder()
			profile.setTRCs(Builder.para(type, parameters))
			Self.expectAccepted(profile.bytes)
		}
	}

	@Test("'para' type 5 is rejected as an unsupported parametric type")
	func paraTypeFiveRejected() {
		var profile = Builder()
		profile.setTag("gTRC", Builder.para(5, [2.4, 1, 0, 0, 0, 0, 0]))
		Self.expectRejected(profile.bytes, .unsupportedParametricType)
	}

	@Test("a 'para' tag shorter than its type's parameters is rejected")
	func truncatedParaRejected() {
		var profile = Builder()
		profile.setTag("rTRC", Builder.para(3, [2.4, 0.9479, 0.0521, 0.0774]))
		Self.expectRejected(profile.bytes, .truncatedParametricCurve)
	}

	@Test("a 'para' type 1 or 2 with zero slope is rejected")
	func paraZeroSlopeRejected() {
		for curve in [Builder.para(1, [2.2, 0, 0]), Builder.para(2, [2.2, 0, 0, 0])] {
			var profile = Builder()
			profile.setTag("bTRC", curve)
			Self.expectRejected(profile.bytes, .invalidParametricCurve)
		}
	}

	@Test("a 'para' function skcms does not call sRGB-ish is rejected")
	func nonSRGBishParaRejected() {
		let curves = [
			Builder.para(0, [-2.2]),
			Builder.para(3, [2.4, -1, 0, 0, 0]),
			Builder.para(3, [2.4, 1, 0, -1, 0]),
			Builder.para(3, [2.4, 1, 1, 0, -0.5]),
			Builder.para(3, [2.4, 1, -0.5, 1, 0.25]),
		]
		for curve in curves {
			var profile = Builder()
			profile.setTag("rTRC", curve)
			Self.expectRejected(profile.bytes, .invalidParametricCurve)
		}
	}

	/// skcms rejects only a major version above 4 (skcms.cc:1389-1393).
	@Test("version 2 and other majors up to 4 are admitted")
	func majorVersionsUpToFourAccepted() {
		for major: UInt8 in [0, 2, 3, 4] {
			var profile = Builder()
			profile.setHeader(8, [major, 0x10, 0, 0])
			Self.expectAccepted(profile.bytes)
		}
	}

	/// A version-5 header declines with `unsupportedVersion`.
	@Test("a major version above 4 is rejected")
	func majorVersionFiveRejected() {
		for major: UInt8 in [5, 255] {
			var profile = Builder()
			profile.setHeader(8, [major, 0, 0, 0])
			Self.expectRejected(profile.bytes, .unsupportedVersion)
		}
	}

	/// skcms and libjxl never read the device class.
	@Test("any device class is admitted")
	func anyDeviceClassAccepted() {
		for deviceClass in ["scnr", "prtr", "spac", "abst", "link", "nmcl", "zzzz"] {
			var profile = Builder()
			profile.setHeader(12, Builder.ascii(deviceClass))
			Self.expectAccepted(profile.bytes)
		}
	}

	/// A matrix/TRC source ignores the PCS (skcms.cc:1414-1495); only XYZ and Lab pass.
	@Test("a Lab connection space with matrix/TRC tags is admitted")
	func labPCSMatrixAccepted() {
		var profile = Builder()
		profile.setHeader(20, Builder.ascii("Lab "))
		Self.expectAccepted(profile.bytes)
	}

	/// skcms.cc:1414-1416.
	@Test("a connection space other than XYZ or Lab is rejected")
	func otherPCSRejected() {
		for space in ["RGB ", "    ", "GRAY"] {
			var profile = Builder()
			profile.setHeader(20, Builder.ascii(space))
			Self.expectRejected(profile.bytes, .unsupportedConnectionSpace)
		}
	}

	/// ColorSpaceFromProfile maps 'RGB ' and 'CMYK' to kRGB (jxl_cms.cc:422-434).
	@Test("RGB and CMYK data spaces derive the RGB colour space")
	func rgbAndCMYKDataSpacesDeriveRGB() throws {
		for space in ["RGB ", "CMYK"] {
			var profile = Builder()
			profile.setHeader(16, Builder.ascii(space))
			#expect(try ICCProfile(validating: profile.bytes).colorSpace == .rgb)
		}
	}

	/// ColorSpaceFromProfile's default case gives kUnknown, which still has primaries.
	@Test("other non-gray data spaces derive the unknown colour space")
	func otherDataSpacesDeriveUnknown() throws {
		for space in ["Lab ", "XYZ ", "YCbr", "HSV ", "3CLR", "    "] {
			var profile = Builder()
			profile.setHeader(16, Builder.ascii(space))
			#expect(try ICCProfile(validating: profile.bytes).colorSpace == .unknown)
		}
		// HasPrimaries holds for kUnknown, so its primaries are still checked.
		var degenerate = Self.identityAdapted()
		degenerate.setHeader(16, Builder.ascii("Lab "))
		degenerate.setTag("gXYZ", Builder.xyz(0, 0.5, 0.1))
		Self.expectRejected(degenerate.bytes, .degeneratePrimaries)
	}

	/// skcms_Transform inverts CMYK source channels before the curves (skcms.cc:2819-2825), so primary i evaluates 1 − e_i.
	@Test("a CMYK matrix profile's primaries use inverted input")
	func cmykMatrixPrimariesUseInvertedInput() {
		// gXYZ + bXYZ cancels, so the primary that excludes red is degenerate exactly
		// when the inputs are inverted.
		var profile = Self.identityAdapted()
		profile.setTRCs(Builder.para(0, [1]))
		profile.setTag("gXYZ", Builder.xyz(0.3, 0.6, 0.1))
		profile.setTag("bXYZ", Builder.xyz(-0.3, -0.6, -0.1))
		Self.expectAccepted(profile.bytes)
		profile.setHeader(16, Builder.ascii("CMYK"))
		Self.expectRejected(profile.bytes, .degeneratePrimaries)
	}

	/// Without all of r/g/bXYZ skcms has no toXYZD50 (skcms.cc:1452-1461, 1354-1357).
	@Test("missing colorants leave the profile unusable as a source")
	func missingColorantNotUsable() {
		for names in [["gXYZ"], ["rXYZ", "gXYZ", "bXYZ"]] {
			var profile = Builder()
			for name in names { profile.removeTag(name) }
			Self.expectRejected(profile.bytes, .notUsableAsSource)
		}
	}

	/// Without all of r/g/bTRC skcms has no TRC (skcms.cc:1439-1449, 1354-1357).
	@Test("missing TRCs leave the profile unusable as a source")
	func missingTRCNotUsable() {
		for names in [["bTRC"], ["rTRC", "gTRC", "bTRC"]] {
			var profile = Builder()
			for name in names { profile.removeTag(name) }
			Self.expectRejected(profile.bytes, .notUsableAsSource)
		}
	}

	/// value_count 0 is gamma 1 (skcms.cc:678-680).
	@Test("an empty 'curv' is the identity and is admitted")
	func identityCurveAccepted() {
		var profile = Builder()
		profile.setTRCs(Builder.curv([]))
		Self.expectAccepted(profile.bytes)
	}

	/// value_count 1 is g = entry/256 (skcms.cc:681-684).
	@Test("a one-entry 'curv' is a u8.8 gamma and is admitted")
	func gammaCurveAccepted() {
		var profile = Builder()
		profile.setTRCs(Builder.curv([0x0233]))
		Self.expectAccepted(profile.bytes)
		// Gamma 0 still maps 0 to 0 and 1 to 1; a one-entry table would be constant.
		profile.setTRCs(Builder.curv([0]))
		Self.expectAccepted(profile.bytes)
	}

	/// A table of two or more 16-bit entries (skcms.cc:685-689).
	@Test("a sampled 'curv' TRC is admitted")
	func sampledCurveAccepted() {
		var profile = Builder()
		profile.setTRCs(Builder.curv([0, 0x8000, 0xFFFF]))
		Self.expectAccepted(profile.bytes)
	}

	/// skcms.cc:653-664 needs 12 + 2·count bytes.
	@Test("a 'curv' shorter than its entries is rejected")
	func truncatedSampledCurveRejected() {
		let tooShort = Builder.curv([0, 0xFFFF]).dropLast()
		let hugeCount = Builder.ascii("curv") + [0, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0, 0]
		let noCount = Builder.ascii("curv") + [0, 0, 0, 0]
		for curve in [Array(tooShort), hugeCount, noCount] {
			var profile = Builder()
			profile.setTag("gTRC", curve)
			Self.expectRejected(profile.bytes, .truncatedSampledCurve)
		}
	}

	/// skcms_Transform reads a table at 0 and 1 as its first and last entries, so a table ending at 0 gives degenerate primaries.
	@Test("a sampled curve's primaries use its table ends")
	func sampledCurvePrimariesUseTableEnds() {
		var profile = Builder()
		profile.setTRCs(Builder.curv([0, 0, 0xFFFF]))
		Self.expectAccepted(profile.bytes)
		profile.setTRCs(Builder.curv([0, 0xFFFF, 0]))
		Self.expectRejected(profile.bytes, .degeneratePrimaries)
	}

	/// read_curve dispatches per tag (skcms.cc:696-710).
	@Test("'para' and 'curv' TRCs may be mixed")
	func mixedCurveTypesAccepted() {
		var profile = Builder()
		profile.setTag("gTRC", Builder.curv([0x0233]))
		profile.setTag("bTRC", Builder.curv([0, 0x4000, 0xFFFF]))
		Self.expectAccepted(profile.bytes)
	}

	/// Gray kTRC with XYZ PCS is usable; primaries are skipped for kGray (jxl_cms.cc:475).
	@Test("a Gray kTRC profile is admitted with the gray colour space")
	func grayKTRCAccepted() throws {
		let profile = Builder.gray(
			kTRC: Builder.para(3, [2.4, 0.9479, 0.0521, 0.0774, 0.0405]))
		Self.expectAccepted(profile.bytes)
		#expect(try ICCProfile(validating: profile.bytes).colorSpace == .gray)
	}

	/// kTRC goes through read_curve (skcms.cc:1422-1436).
	@Test("a sampled Gray kTRC is admitted")
	func graySampledKTRCAccepted() throws {
		let profile = Builder.gray(kTRC: Builder.curv([0, 0x8000, 0xFFFF]))
		Self.expectAccepted(profile.bytes)
		#expect(try ICCProfile(validating: profile.bytes).colorSpace == .gray)
	}

	/// The kTRC branch skips r/g/bTRC and r/g/bXYZ (skcms.cc:1422-1436), so malformed ones there are accepted.
	@Test("a Gray kTRC profile never reads its r/g/b tags")
	func grayKTRCIgnoresMatrixTags() throws {
		var profile = Builder.gray(kTRC: Builder.curv([0x0233]))
		profile.setTRCs(Builder.ascii("sf32") + [0, 0, 0, 0])
		for name in ["rXYZ", "gXYZ", "bXYZ"] {
			profile.setTag(name, Builder.ascii("sf32") + [0, 0, 0, 0])
		}
		Self.expectAccepted(profile.bytes)
		#expect(try ICCProfile(validating: profile.bytes).colorSpace == .gray)
	}

	/// Gray sets toXYZD50 only for an XYZ PCS (skcms.cc:1430-1435).
	@Test("a Gray kTRC with a Lab connection space is not usable")
	func grayLabPCSNotUsable() {
		var profile = Builder.gray(kTRC: Builder.curv([0x0233]))
		profile.setHeader(20, Builder.ascii("Lab "))
		Self.expectRejected(profile.bytes, .notUsableAsSource)
	}

	/// skcms.cc:1422 falls to r/g/b tags; the colour space is still gray.
	@Test("a Gray profile without kTRC takes the RGB tag path")
	func grayWithoutKTRCUsesMatrixTags() throws {
		var profile = Builder()
		profile.setHeader(16, Builder.ascii("GRAY"))
		// IdentifyPrimaries returns early for a gray colour space.
		profile.setTag("rXYZ", Builder.xyz(0, 0, 0))
		Self.expectAccepted(profile.bytes)
		#expect(try ICCProfile(validating: profile.bytes).colorSpace == .gray)
		profile.removeTag("bTRC")
		Self.expectRejected(profile.bytes, .notUsableAsSource)
	}

	/// skcms.cc:1424-1427.
	@Test("a malformed kTRC is rejected")
	func malformedKTRCRejected() {
		// kTRC is read only for a 'GRAY' data space.
		var rgb = Builder()
		rgb.setTag("kTRC", Builder.ascii("sf32") + [0, 0, 0, 0])
		Self.expectAccepted(rgb.bytes)
		Self.expectRejected(
			Builder.gray(kTRC: Builder.ascii("sf32") + [0, 0, 0, 0]).bytes,
			.unsupportedCurveType)
		Self.expectRejected(
			Builder.gray(kTRC: Array(Builder.curv([0, 0xFFFF]).dropLast())).bytes,
			.truncatedSampledCurve)
	}

	/// UnadaptedWhitePoint needs 'wtpt' (jxl_cms.cc:448-471).
	@Test("a Gray profile without 'wtpt' is rejected")
	func grayMissingWhitePointRejected() {
		var profile = Builder.gray(kTRC: Builder.curv([0x0233]))
		profile.removeTag("wtpt")
		Self.expectRejected(profile.bytes, .missingTag(signature: Self.signature("wtpt")))
	}

	@Test("an illuminant more than 0.01 from D50 is rejected")
	func nonD50IlluminantRejected() {
		for (offset, value) in [(68, 0.9505), (72, 1.02), (76, 0.84)] {
			var profile = Builder()
			profile.setHeader(offset, Builder.fixed([value]))
			Self.expectRejected(profile.bytes, .nonD50Illuminant)
		}
	}

	@Test("a colorant that is not an 'XYZ ' of at least 20 bytes is rejected")
	func malformedColorantRejected() {
		let colorant = Builder.rawXYZ(0x83DF, 0x3DBF, -0x45)
		let malformed = [
			Array(colorant.prefix(16)),
			Builder.ascii("sf32") + colorant.dropFirst(4),
		]
		for data in malformed {
			var profile = Builder()
			profile.setTag("rXYZ", data)
			Self.expectRejected(
				profile.bytes, .malformedTag(signature: Self.signature("rXYZ")))
		}
	}

	@Test("a missing 'wtpt' tag is rejected")
	func missingWhitePointRejected() {
		var profile = Builder()
		profile.removeTag("wtpt")
		Self.expectRejected(profile.bytes, .missingTag(signature: Self.signature("wtpt")))
	}

	@Test("a non-'sf32' or short 'chad' is treated as absent")
	func malformedChadTreatedAsAbsent() {
		let singular = Builder.sf32(Array(repeating: 0, count: 9))
		var profile = Builder()
		profile.setTag("chad", singular)
		Self.expectRejected(profile.bytes, .singularAdaptationMatrix)
		for malformed in [
			Builder.ascii("XYZ ") + singular.dropFirst(4), Array(singular.prefix(40)),
		] {
			profile.setTag("chad", malformed)
			Self.expectAccepted(profile.bytes)
		}
	}

	@Test("a non-invertible 'chad' matrix is rejected")
	func singularChadRejected() {
		var profile = Builder()
		profile.setTag(
			"chad", Builder.sf32([0x1_0000, 0, 0, 0x1_0000, 0, 0, 0, 0, 0x1_0000]))
		Self.expectRejected(profile.bytes, .singularAdaptationMatrix)
	}

	@Test("a white point with zero x or y is rejected")
	func degenerateWhitePointRejected() {
		for white in [Builder.xyz(0, 1, 0.8249), Builder.xyz(0.9642, 0, 0.8249)] {
			var profile = Self.identityAdapted()
			profile.setTag("wtpt", white)
			Self.expectRejected(profile.bytes, .degenerateWhitePoint)
		}
	}

	@Test("a primary with zero x or y is rejected")
	func degeneratePrimariesRejected() {
		for colorant in [Builder.xyz(0, 0.5, 0.1), Builder.xyz(0.5, 0, 0.1)] {
			var profile = Self.identityAdapted()
			profile.setTag("gXYZ", colorant)
			Self.expectRejected(profile.bytes, .degeneratePrimaries)
		}
	}

	@Test("TRCs that are 0 at 1 give NaN primaries and are rejected")
	func zeroTRCAtOnePrimariesRejected() {
		var profile = Builder()
		profile.setTRCs(Builder.para(3, [1, 1, 0, 0, 1.5]))
		Self.expectRejected(profile.bytes, .degeneratePrimaries)
	}

	@Test("a white point outside libjxl's custom xy range is rejected")
	func outOfRangeWhitePointRejected() {
		// x = 2.5 and x = 4.5 both exceed the 21-bit range; 4.5 also fails the
		// rough limit of 4.
		for white in [Builder.xyz(5, 1, -4), Builder.xyz(9, 1, -8)] {
			var profile = Self.identityAdapted()
			profile.setTag("wtpt", white)
			Self.expectRejected(profile.bytes, .degenerateWhitePoint)
		}
	}

	@Test("an A2B0, A2B1, B2A0 or B2A1 tag is rejected")
	func lutProfileRejected() {
		for signature in ["A2B0", "A2B1", "B2A0", "B2A1"] {
			var profile = Builder()
			profile.setTag(
				signature, Builder.ascii("mAB ") + [UInt8](repeating: 0, count: 28))
			Self.expectRejected(profile.bytes, .lutTagPresent)
		}
	}

	@Test("A2B2 and B2A2 tags, which skcms never reads, are admitted")
	func unreadLUTTagsAccepted() {
		for signature in ["A2B2", "B2A2"] {
			var profile = Builder()
			profile.setTag(
				signature, Builder.ascii("mAB ") + [UInt8](repeating: 0, count: 28))
			Self.expectAccepted(profile.bytes)
		}
	}

	@Test("a repeated signature resolves to its first tag-table entry")
	func duplicateTagFirstEntryWins() {
		let curve = Builder.ascii("sf32") + [0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0xFF, 0xFF]
		var profile = Builder()
		profile.tags.append(("rTRC", curve))
		Self.expectAccepted(profile.bytes)
		profile.tags.insert(("rTRC", curve), at: 0)
		Self.expectRejected(profile.bytes, .unsupportedCurveType)
	}

	@Test("each primary includes the other channels' TRC at 0")
	func trcAtZeroContributesToPrimaries() {
		var profile = Self.identityAdapted()
		profile.setTag("rXYZ", Builder.xyz(0, 0.5, 0.1))
		Self.expectRejected(profile.bytes, .degeneratePrimaries)
		profile.setTRCs(Builder.para(4, [1, 1, 0, 0, 2, 0, 0.5]))
		Self.expectAccepted(profile.bytes)
	}

	@Test("without 'chad', primaries are adapted by Bradford from the white point")
	func bradfordAdaptsPrimariesWithoutChad() {
		var profile = Self.identityAdapted()
		profile.setTag("wtpt", Builder.xyz(0.9642, 1, -0.025))
		Self.expectAccepted(profile.bytes)
		profile.removeTag("chad")
		Self.expectRejected(profile.bytes, .degeneratePrimaries)
	}

	/// ApplyCICP sets kRGB and returns before the white point and primaries (jxl_cms.cc:957-981, 1034-1041).
	@Test("an SDR cicp that ApplyCICP applies admits as RGB")
	func sdrCICPAdmittedAsRGB() throws {
		for (primaries, transfer) in [(1, 13), (1, 1), (9, 8), (11, 17), (12, 13)]
			as [(UInt8, UInt8)]
		{
			// Without 'wtpt' only an applied cicp admits the profile.
			var profile = Builder()
			profile.removeTag("wtpt")
			profile.setTag("cicp", Builder.cicp(primaries, transfer))
			Self.expectAccepted(profile.bytes)
			#expect(try ICCProfile(validating: profile.bytes).colorSpace == .rgb)
		}
	}

	/// A profile with no 'wtpt' or degenerate colorants is admitted under an applied cicp.
	@Test("an applied cicp skips the white point and primaries checks")
	func appliedCICPSkipsWhitePointAndPrimaries() {
		var profile = Builder()
		profile.removeTag("wtpt")
		profile.setTag("rXYZ", Builder.xyz(0, 0, 0))
		Self.expectRejected(profile.bytes, .missingTag(signature: Self.signature("wtpt")))
		profile.setTag("cicp", Builder.cicp(1, 13))
		Self.expectAccepted(profile.bytes)
	}

	/// cicp is parsed before usable_as_src (skcms.cc:1497-1507), so a missing TRC is notUsableAsSource. Uses an SDR cicp so the HDR rule cannot fire.
	@Test("an applied cicp still needs a usable matrix/TRC source")
	func appliedCICPStillNeedsUsableSource() {
		var profile = Builder()
		profile.removeTag("bTRC")
		profile.setTag("cicp", Builder.cicp(1, 13))
		Self.expectRejected(profile.bytes, .notUsableAsSource)
	}

	/// ApplyCICP always sets kRGB.
	@Test("a Gray profile with an applied cicp derives RGB")
	func grayProfileWithAppliedCICPDerivesRGB() throws {
		var profile = Builder.gray(kTRC: Builder.curv([0x0233]))
		profile.setTag("cicp", Builder.cicp(1, 13))
		Self.expectAccepted(profile.bytes)
		#expect(try ICCProfile(validating: profile.bytes).colorSpace == .rgb)
	}

	/// Transfer 16 and 18 get an HDR intensity target upstream (luminance.cc:13-25); HDR is out of scope. Covers an RGB matrix and a Gray kTRC profile, each otherwise usable.
	@Test("an applied PQ or HLG cicp is rejected as HDR")
	func hdrCICPRejected() {
		for base in [Builder(), Builder.gray(kTRC: Builder.curv([0x0233]))] {
			for transfer: UInt8 in [16, 18] {
				var profile = base
				profile.setTag("cicp", Builder.cicp(9, transfer))
				Self.expectRejected(profile.bytes, .highDynamicRangeTransfer)
			}
		}
	}

	/// skcms_Transform still evaluates a cicp PQ/HLG curve in place of the TRCs (skcms.cc:2608-2616, 2852-2858), for primaries and, through DetectTransferFunction (jxl_cms.cc:1054; skcms.cc:1741-1781), for Gray too. So every transfer 16 or 18 is HDR. Covers an RGB matrix and a Gray kTRC profile, each otherwise usable.
	@Test("a PQ or HLG cicp that ApplyCICP declines is rejected as HDR")
	func declinedHDRCICPRejected() {
		let declined = [
			Builder.cicp(9, 16, matrix: 1), Builder.cicp(9, 16, fullRange: 0),
			Builder.cicp(2, 16), Builder.cicp(2, 18), Builder.cicp(9, 18, matrix: 9),
		]
		for base in [Builder(), Builder.gray(kTRC: Builder.curv([0x0233]))] {
			for cicp in declined {
				var profile = base
				profile.setTag("cicp", cicp)
				Self.expectRejected(profile.bytes, .highDynamicRangeTransfer)
			}
		}
	}

	/// With an SDR transfer, matrix_coefficients ≠ 0, full_range ≠ 1, or unknown transfer or primaries fall through (jxl_cms.cc:961-967).
	@Test("an SDR cicp ApplyCICP declines takes the matrix/TRC path")
	func unappliedCICPUsesMatrixPath() {
		let declined = [
			Builder.cicp(1, 13, matrix: 1), Builder.cicp(1, 13, fullRange: 0),
			Builder.cicp(2, 13), Builder.cicp(1, 5),
		]
		for cicp in declined {
			var profile = Builder()
			profile.setTag("cicp", cicp)
			Self.expectAccepted(profile.bytes)
			profile.removeTag("wtpt")
			Self.expectRejected(
				profile.bytes, .missingTag(signature: Self.signature("wtpt")))
		}
	}

	/// read_cicp needs type 'cicp' and 12 bytes (skcms.cc:1315-1327).
	@Test("a malformed cicp tag is rejected")
	func malformedCICPRejected() {
		for tag in [
			Builder.ascii("cicp") + [0, 0, 0, 0, 1, 13, 0],
			Builder.ascii("sf32") + [0, 0, 0, 0, 1, 13, 0, 1],
		] {
			var profile = Builder()
			profile.setTag("cicp", tag)
			Self.expectRejected(
				profile.bytes, .malformedTag(signature: Self.signature("cicp")))
		}
	}

	@Test("big-endian intents 0 through 3 are admitted")
	func bigEndianIntentsAccepted() {
		for intent: UInt8 in 0...3 {
			var profile = Builder()
			profile.setHeader(64, [0, 0, 0, intent])
			Self.expectAccepted(profile.bytes)
		}
	}

	@Test("an intent valid only when read little-endian is rejected")
	func byteReversedIntentRejected() {
		var profile = Builder()
		profile.setHeader(64, [1, 0, 0, 0])
		Self.expectRejected(profile.bytes, .unsupportedRenderingIntent)
	}

	@Test("a big-endian intent of 4 is rejected")
	func intentFourRejected() {
		var profile = Builder()
		profile.setHeader(64, [0, 0, 0, 4])
		Self.expectRejected(profile.bytes, .unsupportedRenderingIntent)
	}

	@Test("a tag running past the profile end is rejected")
	func tagOutOfBoundsRejected() {
		var bytes = Builder().bytes
		let lastSize = 132 + 12 * 7 + 8
		bytes[lastSize + 3] += 1
		Self.expectRejected(bytes, .invalidTagExtent)
		Self.expectRejected(bytes + [0, 0, 0, 0], .invalidTagExtent)
	}

	@Test("a tag smaller than 4 bytes is rejected")
	func tagSmallerThanFourBytesRejected() {
		var bytes = Builder().bytes
		bytes.replaceSubrange(132 + 8..<132 + 12, with: [0, 0, 0, 3])
		Self.expectRejected(bytes, .invalidTagExtent)
	}

	@Test("a profile shorter than its 132-byte header and tag count is rejected")
	func truncatedHeaderRejected() {
		Self.expectRejected(Array(Builder().bytes.prefix(131)), .truncatedHeader)
	}

	@Test("a declared size beyond the byte count is rejected")
	func declaredSizeBeyondDataRejected() {
		Self.expectRejected(Array(Builder().bytes.dropLast()), .invalidDeclaredSize)
	}

	@Test("a tag table larger than the declared size is rejected despite trailing bytes")
	func tagCountBeyondDeclaredSizeRejected() {
		var bytes = Builder().bytes + [UInt8](repeating: 0, count: 1024)
		bytes.replaceSubrange(128..<132, with: Builder.be32(40))
		Self.expectRejected(bytes, .invalidDeclaredSize)
	}

	@Test("bytes after the declared size are accepted")
	func trailingBytesAccepted() {
		Self.expectAccepted(Builder().bytes + [0, 0, 0, 0])
	}

	@Test("a profile without the 'acsp' signature is rejected")
	func missingAcspSignatureRejected() {
		var profile = Builder()
		profile.setHeader(36, Builder.ascii("ascp"))
		Self.expectRejected(profile.bytes, .badSignature)
	}
}

/// Profiles with lookup tables are admitted exactly when skcms parses them
/// and libjxl finds storable primaries through them.
extension ICCProfileTests {
	@Test(
		"an A2B0 takes precedence over the matrix and TRCs for the primaries (skcms.cc:2852-2893)",
		.disabled("not yet implemented"))
	func a2bPreferredOverTRC() {}

	@Test(
		"A2B1 is read only without an A2B0, and B2A1 only without a B2A0 (skcms.cc:1464-1496)",
		.disabled("not yet implemented"))
	func firstPresentLUTTagRead() {}

	@Test(
		"a profile whose only source is an A2B is usable (skcms.cc:1354-1357)",
		.disabled("not yet implemented"))
	func a2bOnlyProfileUsable() {}

	@Test(
		"a Gray profile with an A2B is usable with a Lab PCS or no kTRC, its A2B validated but not evaluated",
		.disabled("not yet implemented"))
	func grayA2BProfileUsable() {}

	@Test(
		"a matrix/TRC profile with a valid B2A and no A2B is admitted through its matrix",
		.disabled("not yet implemented"))
	func b2aOnlyMatrixProfileAccepted() {}

	@Test(
		"a malformed A2B or B2A rejects the profile, even with a usable matrix",
		.disabled("not yet implemented"))
	func malformedLUTRejected() {}

	@Test(
		"primaries an A2B maps outside Customxy's range are rejected",
		.disabled("not yet implemented"))
	func lutDegeneratePrimariesRejected() {}
}
