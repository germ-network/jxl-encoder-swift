import Foundation
import Testing

@testable import JXLEncoder

/// The candidate profiles libjxl writes for a colour encoding, and the
/// transfer function it detects by comparing a profile with them.
@Suite("ICC colour encoding")
struct ICCColorEncodingTests {
	@Test(
		"SetGamma rejects gammas outside [1/8192, 1], maps values within 1e-3 of 1 and 1/2.6 to Linear and DCI, and stores roundf(g·1e7) otherwise"
	)
	func setGamma() {
		#expect(ICCColorEncoding.TransferFunction(gamma: 0) == nil)
		#expect(ICCColorEncoding.TransferFunction(gamma: -0.5) == nil)
		#expect(ICCColorEncoding.TransferFunction(gamma: 1.0 / 8193.0) == nil)
		#expect(ICCColorEncoding.TransferFunction(gamma: 1.0001) == nil)

		#expect(
			ICCColorEncoding.TransferFunction(gamma: 1.0 / 8192.0)
				== .gamma(tenMillionths: 1221))
		#expect(ICCColorEncoding.TransferFunction(gamma: 1.0) == .linear)
		#expect(ICCColorEncoding.TransferFunction(gamma: 0.999001) == .linear)
		#expect(
			ICCColorEncoding.TransferFunction(gamma: 0.9989)
				== .gamma(tenMillionths: 9_989_000))

		let dci = 1.0 / 2.6
		#expect(ICCColorEncoding.TransferFunction(gamma: dci) == .dci)
		#expect(ICCColorEncoding.TransferFunction(gamma: dci + 0.000999) == .dci)
		#expect(ICCColorEncoding.TransferFunction(gamma: dci - 0.000999) == .dci)
		#expect(
			ICCColorEncoding.TransferFunction(gamma: 1.0 / 2.2)
				== .gamma(tenMillionths: 4_545_455))
		// Pin roundf(Float(gamma * 1e7)) away-from-zero rounding (double would round to 4_545_454).
		#expect(
			ICCColorEncoding.TransferFunction(gamma: 0.45454543)
				== .gamma(tenMillionths: 4_545_455))
	}

	@Test(
		"white points and primaries within 1e-3 of a named value snap to it; others are stored in millionths"
	)
	func whitePointAndPrimariesSnap() {
		let srgbPrimaries = [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)]
		let d65Near = ICCColorEncoding(
			whitePoint: (0.3127 + 0.000999, 0.3290 - 0.000999), primaries: srgbPrimaries
		)
		#expect(d65Near.whitePoint == .d65)
		#expect(d65Near.primaries == .sRGB)

		let eNear = ICCColorEncoding(
			whitePoint: (1.0 / 3.0 + 0.0009, 1.0 / 3.0 - 0.0009),
			primaries: [(0.708 - 0.000999, 0.292), (0.170, 0.797), (0.131, 0.046)])
		#expect(eNear.whitePoint == .e)
		#expect(eNear.primaries == .bt2100)

		let dciNear = ICCColorEncoding(
			whitePoint: (0.314, 0.351 + 0.000999),
			primaries: [(0.680, 0.320), (0.265, 0.690), (0.150, 0.060)])
		#expect(dciNear.whitePoint == .dci)
		#expect(dciNear.primaries == .p3)

		let custom = ICCColorEncoding(
			whitePoint: (0.3127 + 0.0011, 0.3290),
			primaries: [(0.64 + 0.0011, 0.33), (0.30, 0.60), (0.15, 0.06)])
		#expect(
			custom.whitePoint
				== .custom(ICCColorEncoding.Chromaticity(x: 313_800, y: 329_000)))
		#expect(
			custom.primaries
				== .custom(
					red: ICCColorEncoding.Chromaticity(x: 641_100, y: 330_000),
					green: ICCColorEncoding.Chromaticity(
						x: 300_000, y: 600_000),
					blue: ICCColorEncoding.Chromaticity(x: 150_000, y: 60_000)))

		let gray = ICCColorEncoding(whitePoint: (0.3127, 0.3290), primaries: nil)
		#expect(gray.primaries == nil)

		// Pin roundf(Float(v * 1e6)) away-from-zero rounding (both .toNearestOrEven and double differ).
		let halfTie = ICCColorEncoding(whitePoint: (0.3138005, 0.3290), primaries: nil)
		#expect(
			halfTie.whitePoint
				== .custom(ICCColorEncoding.Chromaticity(x: 313_801, y: 329_000)))
		let floatTie = ICCColorEncoding(whitePoint: (0.31380049999, 0.3290), primaries: nil)
		#expect(
			floatTie.whitePoint
				== .custom(ICCColorEncoding.Chromaticity(x: 313_801, y: 329_000)))
	}

	@Test(
		"sRGB primaries write the values GetPrimaries returns, not the snap literals (color_encoding_cms.h:352-397)"
	)
	func sRGBPrimariesUseCanonicalValues() throws {
		let srgb = ICCColorEncoding(
			whitePoint: (0.3127, 0.3290),
			primaries: [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)])
		let source = try #require(srgb.candidate(for: .sRGB))
		guard case .matrixTRC(_, let toXYZD50) = source else {
			Issue.record("Expected matrixTRC source")
			return
		}
		// Canonical GetPrimaries (0.639998686, 0.330010138, ...) gives D50-adapted s15 red X 0x6f9f
		// (28575 / 65536), whereas substituting all three snap literals (0.64, 0.33, ...) gives 0x6fa2.
		#expect(toXYZD50[0][0] == Float(28575) / 65536)
	}

	@Test(
		"SDR and gamma candidates carry the para curves and D50-adapted colorants MaybeCreateProfile writes"
	)
	func sdrCandidatesCarryParametricTRCs() throws {
		let encoding = ICCColorEncoding(
			whitePoint: (0.3127, 0.3290),
			primaries: [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)])
		let srgb = try #require(encoding.candidate(for: .sRGB))
		guard case .matrixTRC(let srgbCurves, _) = srgb else {
			Issue.record("Expected matrixTRC for sRGB")
			return
		}
		#expect(srgbCurves.count == 3)
		#expect(srgbCurves[0] == srgbCurves[1] && srgbCurves[1] == srgbCurves[2])
		#expect(srgbCurves[0].table.isEmpty)
		#expect(srgbCurves[0].g == Float(Int32((Float(2.4) * 65536).rounded())) / 65536)

		let linear = try #require(encoding.candidate(for: .linear))
		guard case .matrixTRC(let linearCurves, _) = linear else {
			Issue.record("Expected matrixTRC for linear")
			return
		}
		#expect(
			linearCurves[0].g == 1 && linearCurves[0].a == 1 && linearCurves[0].c == 1
				&& linearCurves[0].d == 0)

		let gammaTF = try #require(ICCColorEncoding.TransferFunction(gamma: 1.0 / 2.2))
		let gamma = try #require(encoding.candidate(for: gammaTF))
		guard case .matrixTRC(let gammaCurves, _) = gamma else {
			Issue.record("Expected matrixTRC for gamma")
			return
		}
		#expect(gammaCurves[0].a == 1 && gammaCurves[0].d == 0)
		#expect(abs(gammaCurves[0].g - 2.2) < 1e-4)

		for tf: ICCColorEncoding.TransferFunction in [.bt709, .dci] {
			guard case .matrixTRC? = encoding.candidate(for: tf) else {
				Issue.record("Expected matrixTRC for \(tf)")
				return
			}
		}
	}

	@Test(
		"PQ and HLG candidates for named primaries at D65, and P3 at DCI, evaluate through skcms's cicp curve; 2100 or sRGB at DCI do not (jxl_cms_internal.h:249-260)"
	)
	func toneMappableHDRCandidateUsesCICP() throws {
		let p3 = [(0.680, 0.320), (0.265, 0.690), (0.150, 0.060)]
		let srgb = [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)]
		let bt2100 = [(0.708, 0.292), (0.170, 0.797), (0.131, 0.046)]

		for (wp, prims) in [
			((0.3127, 0.3290), p3),
			((0.314, 0.351), p3),
			((0.3127, 0.3290), srgb),
			((0.3127, 0.3290), bt2100),
		] {
			let enc = ICCColorEncoding(whitePoint: wp, primaries: prims)
			for tf: ICCColorEncoding.TransferFunction in [.pq, .hlg] {
				let source = try #require(enc.candidate(for: tf))
				guard case .highDynamicRange(let hdrTF, _) = source else {
					Issue.record("Expected highDynamicRange for \(tf)")
					return
				}
				#expect(hdrTF == (tf == .pq ? .pq : .hlg))
			}
		}

		let custom = [(0.65, 0.33), (0.30, 0.60), (0.15, 0.06)]
		for (wp, prims) in [
			((0.314, 0.351), bt2100),
			((0.314, 0.351), srgb),
			((1.0 / 3.0, 1.0 / 3.0), p3),
			((0.3127, 0.3290), custom),
		] {
			let enc = ICCColorEncoding(whitePoint: wp, primaries: prims)
			for tf: ICCColorEncoding.TransferFunction in [.pq, .hlg] {
				let source = try #require(enc.candidate(for: tf))
				guard case .matrixTRC = source else {
					Issue.record(
						"Expected matrixTRC (not CanToneMap) for \(tf)")
					return
				}
			}
		}
	}

	@Test(
		"any other PQ or HLG candidate is a 64-entry curv without tone mapping (jxl_cms_internal.h:197-233)"
	)
	func otherHDRCandidateIsSixtyFourEntryTable() throws {
		let enc = ICCColorEncoding(
			whitePoint: (1.0 / 3.0, 1.0 / 3.0),
			primaries: [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)])
		for tf: ICCColorEncoding.TransferFunction in [.pq, .hlg] {
			let source = try #require(enc.candidate(for: tf))
			guard case .matrixTRC(let curves, _) = source else {
				Issue.record("Expected matrixTRC for \(tf)")
				return
			}
			#expect(curves.count == 3)
			#expect(curves[0].table.count == 64)
			#expect(curves[0].table.first == 0)
			#expect(curves[0].table.last == 1)
			#expect(curves[0] == curves[1] && curves[1] == curves[2])
		}
	}

	@Test(
		"a Gray candidate repeats its kTRC through the diagonal of the fixed D50 header illuminant"
	)
	func grayCandidateUsesFixedIlluminant() throws {
		let gray = ICCColorEncoding(whitePoint: (0.3127, 0.3290), primaries: nil)
		let expectedMatrix: [[Float]] = [
			[Float(0x0000_F6D6) / 65536, 0, 0],
			[0, 1, 0],
			[0, 0, Float(0x0000_D32D) / 65536],
		]
		for tf: ICCColorEncoding.TransferFunction in [.sRGB, .pq] {
			let source = try #require(gray.candidate(for: tf))
			guard case .matrixTRC(let curves, let toXYZD50) = source else {
				Issue.record("Expected matrixTRC for Gray \(tf)")
				return
			}
			#expect(curves.count == 3)
			#expect(curves[0] == curves[1] && curves[1] == curves[2])
			#expect(toXYZD50 == expectedMatrix)
		}
	}

	@Test(
		"every candidate equals the source parsed from pinned libjxl's candidate bytes for the same encoding"
	)
	func candidatesMatchPinnedLibjxl() throws {
		let goldens = try ICCDetectGoldens.load()
		#expect(goldens.profiles.count == 18)

		var compared = 0
		var nilCandidates = 0
		for entry in goldens.profiles {
			let encoding = entry.encoding
			for cand in entry.candidates {
				let tf: ICCColorEncoding.TransferFunction
				switch cand.tf {
				case "bt709": tf = .bt709
				case "linear": tf = .linear
				case "sRGB": tf = .sRGB
				case "pq": tf = .pq
				case "dci": tf = .dci
				case "hlg": tf = .hlg
				case "gamma":
					tf = try #require(
						ICCColorEncoding.TransferFunction(gamma: cand.gamma)
					)
				default:
					Issue.record("Unexpected candidate tf \(cand.tf)")
					continue
				}
				if let base64 = cand.icc {
					let bytes = [UInt8](
						try #require(Data(base64Encoded: base64)))
					let parsed = try ICCParsedProfile(bytes)
					#expect(
						encoding.candidate(for: tf) == parsed.source,
						"\(entry.name) candidate \(cand.tf)")
					compared += 1
				} else {
					#expect(encoding.candidate(for: tf) == nil)
					nilCandidates += 1
				}
			}
		}
		#expect(compared == 109)
		#expect(nilCandidates == 7)
	}

	typealias Builder = ICCProfileTests.Builder

	/// A matrix/TRC profile with sRGB's D50 colorants, D65 white and the given
	/// curves, which libjxl reads as sRGB primaries with a D65 white point.
	private static func srgbProfile(
		r: [UInt8], g: [UInt8], b: [UInt8]
	) throws -> ICCParsedProfile {
		var profile = Builder()
		profile.setTag("rXYZ", Builder.xyz(0.4360747, 0.2225045, 0.0139322))
		profile.setTag("gXYZ", Builder.xyz(0.3850649, 0.7168786, 0.0971045))
		profile.setTag("bXYZ", Builder.xyz(0.1430804, 0.0606169, 0.7141733))
		profile.setTag("rTRC", r)
		profile.setTag("gTRC", g)
		profile.setTag("bTRC", b)
		return try ICCParsedProfile(profile.bytes)
	}

	private static let srgbEncoding = ICCColorEncoding(
		whitePoint: (x: 0.3127, y: 0.3290),
		primaries: [(x: 0.64, y: 0.33), (x: 0.30, y: 0.60), (x: 0.15, y: 0.06)])

	@Test(
		"detection returns the first match: the gamma pre-check, then 709, Linear, sRGB, PQ, DCI, HLG"
	)
	func firstMatchingCandidateWins() throws {
		#expect(
			ICCColorEncoding.TransferFunction.detectionOrder
				== [.bt709, .linear, .sRGB, .pq, .dci, .hlg])

		// A pure power of 2.58 is also within a byte of the DCI candidate, but
		// the gamma pre-check comes first.
		let power = Builder.para(0, [2.58])
		let parsed = try Self.srgbProfile(r: power, g: power, b: power)
		let dci = try #require(Self.srgbEncoding.candidate(for: .dci))
		#expect(dci.isApproximatelyEqual(to: parsed.source))
		#expect(
			Self.srgbEncoding.transferFunction(of: parsed)
				== .gamma(tenMillionths: 3_875_966))

		let srgb = Builder.para(3, [2.4, 1 / 1.055, 0.055 / 1.055, 1 / 12.92, 0.04045])
		#expect(
			Self.srgbEncoding.transferFunction(
				of: try Self.srgbProfile(r: srgb, g: srgb, b: srgb)) == .sRGB)

		let wild = Builder.para(0, [1.7])
		let other = Builder.para(0, [3.1])
		#expect(
			Self.srgbEncoding.transferFunction(
				of: try Self.srgbProfile(r: wild, g: other, b: wild)) == nil)
	}

	@Test(
		"the gamma pre-check reads the first TRC's parametric curve for every channel and fits no table curve (jxl_cms.cc:545-566)"
	)
	func gammaPreCheckReadsFirstTRC() throws {
		// Channels 1 and 2 are not pure powers (a != 1) and have another g, but the
		// first curve is a pure power, so upstream takes its gamma for all three
		// and the candidate matches.
		let power = Builder.para(0, [2.2])
		let almostPower = Builder.para(1, [2.201, 1.0001, 0])
		let mixed = try Self.srgbProfile(r: power, g: almostPower, b: almostPower)
		#expect(
			Self.srgbEncoding.transferFunction(of: mixed)
				== .gamma(tenMillionths: 4_545_461))

		// Without a pure power first, no channel has a gamma.
		let reversed = try Self.srgbProfile(r: almostPower, g: power, b: power)
		#expect(Self.srgbEncoding.transferFunction(of: reversed) == nil)

		// A table curve is never a power and is never fitted.
		let table = Builder.curv(
			(0..<4096).map { UInt16((pow(Double($0) / 4095, 2.2) * 65535).rounded()) })
		let tabled = try Self.srgbProfile(r: power, g: table, b: table)
		#expect(Self.srgbEncoding.transferFunction(of: tabled) == nil)
		let tableFirst = try Self.srgbProfile(r: table, g: power, b: power)
		#expect(Self.srgbEncoding.transferFunction(of: tableFirst) == nil)
	}

	@Test(
		"no candidate where MaybeCreateProfile fails: white x outside [0, 1] or y outside (0, 1], a Gray wtpt beyond s15, singular primaries"
	)
	func candidateIsNilWhereMaybeCreateProfileFails() {
		let srgb = [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)]
		for badWP in [(-0.01, 0.33), (1.01, 0.33), (0.31, 0.0), (0.31, -0.1), (0.31, 1.01)]
		{
			#expect(
				ICCColorEncoding(whitePoint: badWP, primaries: srgb)
					.candidate(for: .sRGB) == nil)
		}

		// Gray with tiny y overflows s15Fixed16 wtpt (1 / y > 32767.995).
		#expect(
			ICCColorEncoding(whitePoint: (0.3, 1e-5), primaries: nil)
				.candidate(for: .sRGB) == nil)

		// Singular primaries: identical points, and collinear points whose
		// determinant is nonzero in Float but below 1e-10 in magnitude.
		#expect(
			ICCColorEncoding(
				whitePoint: (0.3127, 0.3290),
				primaries: [(0.3, 0.3), (0.3, 0.3), (0.3, 0.3)]
			).candidate(for: .sRGB) == nil)
		#expect(
			ICCColorEncoding(
				whitePoint: (0.3, 0.15),
				primaries: [(0.6, 0.3), (0.3, 0.15), (0.1, 0.05)]
			).candidate(for: .sRGB) == nil)
	}
}

/// What the jxl-icc-detect oracle recorded for each profile: libjxl's colour
/// encoding fields, the transfer function it detects and the candidate
/// profiles it compares against.
struct ICCDetectGoldens: Decodable {
	struct Candidate: Decodable {
		let tf: String
		let gamma: Double
		let icc: String?
	}

	struct Profile: Decodable {
		let name: String
		let jpeg: String?
		let profile: String
		let colorSpace: Int
		let whitePointXY: [Double]
		let primariesRedXY: [Double]
		let primariesGreenXY: [Double]
		let primariesBlueXY: [Double]
		let transferFunctionName: String
		let gamma: Double
		let gammaFromTableFit: Bool
		let candidates: [Candidate]

		enum CodingKeys: String, CodingKey {
			case name, jpeg, profile, gamma, candidates
			case colorSpace = "color_space"
			case whitePointXY = "white_point_xy"
			case primariesRedXY = "primaries_red_xy"
			case primariesGreenXY = "primaries_green_xy"
			case primariesBlueXY = "primaries_blue_xy"
			case transferFunctionName = "transfer_function_name"
			case gammaFromTableFit = "gamma_from_table_fit"
		}

		var bytes: [UInt8] { [UInt8](Data(base64Encoded: profile) ?? Data()) }

		/// The encoding libjxl derived from the profile, from the white point and
		/// primaries it recorded.
		var encoding: ICCColorEncoding {
			let primaries: [(x: Double, y: Double)]? =
				colorSpace == 1
				? nil
				: [primariesRedXY, primariesGreenXY, primariesBlueXY].map {
					(x: $0[0], y: $0[1])
				}
			return ICCColorEncoding(
				whitePoint: (x: whitePointXY[0], y: whitePointXY[1]),
				primaries: primaries)
		}

		/// The transfer function libjxl detected, nil for Unknown.
		var detected: ICCColorEncoding.TransferFunction? {
			switch transferFunctionName {
			case "bt709": .bt709
			case "linear": .linear
			case "sRGB": .sRGB
			case "pq": .pq
			case "dci": .dci
			case "hlg": .hlg
			case "gamma": ICCColorEncoding.TransferFunction(gamma: gamma)
			default: nil
			}
		}
	}

	let profiles: [Profile]

	static func load() throws -> ICCDetectGoldens {
		try JSONDecoder().decode(
			ICCDetectGoldens.self,
			from: Data(JPEGParserTests.fixture("icc_detect_goldens", "json")))
	}

	func profile(named name: String) throws -> Profile {
		try #require(profiles.first { $0.name == name }, "no golden named \(name)")
	}
}
