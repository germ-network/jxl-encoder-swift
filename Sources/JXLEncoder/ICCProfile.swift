//
//  ICCProfile.swift
//  JXLEncoder
//
//  Admission of an embedded ICC profile into the coded-ICC header path. Ports
//  skcms `skcms_ParseWithA2BPriority` (third_party/skcms/skcms.cc), with the
//  curve and lookup-table readers of ICCTransform.swift, and libjxl
//  `JxlCmsSetFieldsFromICC` (lib/jxl/cms/jxl_cms.cc), which finds a colour
//  profile's primaries by evaluating it.
//

/// An embedded ICC profile that libjxl's encoder would accept and whose
/// colour encoding libjxl derives. Its bytes are nonempty and are carried
/// verbatim into the codestream.
public struct ICCProfile: Equatable, Sendable {
	/// The profile exactly as embedded in the source.
	public let bytes: [UInt8]

	/// The header `color_space` libjxl derives from the profile, whatever the
	/// source's component count.
	let colorSpace: ColorSpace

	/// libjxl's `ColorSpace` values that a profile can produce (XYB never).
	enum ColorSpace: UInt8, Equatable, Sendable {
		case rgb = 0
		case gray = 1
		case unknown = 3
	}

	/// Why a profile falls outside the admitted family. Every case declines
	/// coefficient recompression, so the caller decodes pixels instead.
	enum Rejection: Error, Equatable, Sendable {
		/// Shorter than the 132 bytes of header and tag count (skcms.cc:1362,
		/// 1369).
		case truncatedHeader
		/// The header's size field exceeds the byte count or cannot hold the
		/// header and tag table (skcms.cc:1388-1392). Trailing bytes beyond the
		/// declared size are accepted, as upstream does.
		case invalidDeclaredSize
		/// No 'acsp' file signature at byte 36.
		case badSignature
		/// Major version above 4 (skcms.cc:1389-1393).
		case unsupportedVersion
		/// Profile connection space other than 'XYZ ' or 'Lab ' (skcms.cc:1414-1416).
		case unsupportedConnectionSpace
		/// Neither a complete matrix/TRC, a Gray kTRC with an XYZ connection
		/// space nor an A2B0/A2B1 lookup table, so skcms cannot use it as a
		/// source (skcms.cc:1354-1357).
		case notUsableAsSource
		/// Header illuminant more than 0.01 from D50 in any component.
		case nonD50Illuminant
		/// Rendering intent outside 0...3 when read big-endian.
		case unsupportedRenderingIntent
		/// A tag smaller than 4 bytes or running past the profile
		/// (skcms.cc:1405-1412).
		case invalidTagExtent
		/// The 'wtpt' tag is absent.
		case missingTag(signature: UInt32)
		/// A colorant or 'wtpt' tag that is not an 'XYZ ' of at least 20 bytes, or
		/// a 'cicp' tag that is not type 'cicp' of at least 12 bytes
		/// (skcms.cc:1315-1327).
		/// A malformed 'chad' is not this case: like `skcms_GetCHAD`
		/// (skcms.cc:451-459) it counts as absent.
		case malformedTag(signature: UInt32)
		/// The A2B or B2A tag skcms reads (A2B0 before A2B1, B2A0 before B2A1)
		/// fails `read_a2b` or `read_b2a`, which fails the whole parse
		/// (skcms.cc:1464-1496).
		case malformedLookupTable(signature: UInt32)
		/// A 'cicp' tag naming PQ or HLG that `ApplyCICP` applies, or one on a
		/// profile with a to-XYZ matrix (colorants, or a Gray kTRC), or curves
		/// that `DetectTransferFunction` matches to PQ or HLG
		/// (jxl_cms.cc:540-583). skcms evaluates an unapplied cicp curve in
		/// place of the TRCs only with `has_toXYZD50` (skcms.cc:2852-2858), so upstream sets an HDR intensity target when
		/// `ApplyCICP` applies it and can when the curve is evaluated
		/// (jxl_cms.cc:1054); it does so for a detected transfer function too
		/// (encode.cc:1385-1391).
		case highDynamicRangeTransfer
		/// A TRC that is neither a 'para' nor a 'curv' curve.
		case unsupportedCurveType
		/// A 'curv' tag shorter than its entry count (skcms.cc:653-664).
		case truncatedSampledCurve
		/// A 'para' function type above 4.
		case unsupportedParametricType
		/// A 'para' tag too short for its function type (skcms.cc:592-595).
		case truncatedParametricCurve
		/// A 'para' type 1 or 2 with zero slope, or a function skcms's
		/// `skcms_TransferFunction_isSRGBish` rejects: non-finite, negative
		/// a, c, d or g, or a·d + b < 0 (skcms.cc:135-190, 643).
		case invalidParametricCurve
		/// A well-formed 'chad' that `skcms_Matrix3x3_invert` rejects: zero
		/// determinant or a non-finite float reciprocal (skcms.cc:1930-1941,
		/// jxl_cms.cc:463-466).
		case singularAdaptationMatrix
		/// An unadapted white-point xy that `SetWhitePoint` rejects: NaN, rounding to
		/// zero millionths, or outside `Customxy`'s range (|v| ≥ 4 or roundf(v·1e6)
		/// outside [-0x200000, 0x1FFFFF]) (color_encoding_cms.h:128-136, 466-470, 484,
		/// 589-600); or, with no 'chad', |y| < 1e-12, which `CIEXYZFromWhiteCIExy`
		/// rejects (jxl_cms_internal.h:235-243).
		case degenerateWhitePoint
		/// A primary's unadapted xy that `SetPrimaries` rejects: NaN (from an all-zero
		/// XYZ, jxl_cms.cc:334-340), rounding to zero millionths, or outside `Customxy`'s
		/// range (color_encoding_cms.h:128-136, 399-406, 429-431, 602-615).
		case degeneratePrimaries
	}

	/// Admits exactly the profiles `ICCParsedProfile` parses as usable sources
	/// and libjxl's CMS accepts: big-endian intent 0–3, no PQ or HLG 'cicp' that
	/// `ApplyCICP` applies or whose curve skcms evaluates (with `has_toXYZD50`), and
	/// then either a 'cicp' tag `ApplyCICP` applies, or a 'wtpt', an invertible
	/// well-formed 'chad' if any, and storable white-point and primary
	/// chromaticities, and, for an RGB or Gray data space, curves that
	/// `DetectTransferFunction` does not match to PQ or HLG. The primaries come
	/// from evaluating `parsed.source` (jxl_cms.cc:473-519); a Gray profile has
	/// none. The rendering-intent rule is stricter than jxl_cms.cc:1007-1032,
	/// which also tolerates little-endian.
	init(validating bytes: [UInt8]) throws(Rejection) {
		let parsed = try ICCParsedProfile(bytes)
		guard Self.be32(bytes[...], 64) <= 3 else { throw .unsupportedRenderingIntent }
		if let cicp = parsed.cicp {
			// `ApplyCICP` (jxl_cms.cc:940-981) names the encoding, and
			// `JxlCmsSetFieldsFromICC` returns before the white point and primaries
			// are read (jxl_cms.cc:1034-1041).
			let appliesKnownTransfer =
				cicp.matrix == 0 && cicp.fullRange == 1
				&& [1, 9, 11, 12].contains(cicp.primaries)
			// Unapplied, a PQ or HLG curve replaces the TRCs only with
			// `has_toXYZD50` (skcms.cc:2852-2858), which `parsed.source` records;
			// an A2B-only source keeps its lookup table.
			if case .highDynamicRange = parsed.source {
				throw .highDynamicRangeTransfer
			}
			guard !appliesKnownTransfer || (cicp.transfer != 16 && cicp.transfer != 18)
			else {
				throw .highDynamicRangeTransfer
			}
			if appliesKnownTransfer, [1, 8, 13, 17].contains(cicp.transfer) {
				self.bytes = bytes
				self.colorSpace = .rgb
				return
			}
		}

		let white = try Self.xyz("wtpt", in: parsed.tags)
		var inverseCHAD: [[Float]]?
		if let chad = parsed.tags[Self.signature("chad")], chad.count >= 44,
			Self.be32(chad, 0) == Self.signature("sf32")
		{
			let rows = (0..<3).map { r in
				(0..<3).map { Self.fixed(chad, 8 + 12 * r + 4 * $0) }
			}
			guard let inverse = Self.invert(rows) else {
				throw .singularAdaptationMatrix
			}
			inverseCHAD = inverse
		}
		let whitePoint = Self.chromaticity(
			inverseCHAD.map { Self.product($0, white) } ?? white)
		guard Self.isStorable(whitePoint) else { throw .degenerateWhitePoint }

		let colorSpace = Self.colorSpace(dataSpace: parsed.dataSpace)
		let cmyk = parsed.dataSpace == Self.signature("CMYK")
		var primaries: [(x: Double, y: Double)] = []
		if colorSpace != .gray {
			guard let toUnadapted = inverseCHAD ?? Self.bradford(toWhite: whitePoint)
			else {
				throw .degenerateWhitePoint
			}
			for primary in 0..<3 {
				let rgb: [Float] = (0..<3).map { $0 == primary ? 1 : 0 }
				let xyz = Self.product(
					toUnadapted, parsed.source.xyzD50(rgb, cmyk: cmyk))
				let xy = Self.chromaticity(xyz)
				guard Self.isStorable(xy) else { throw .degeneratePrimaries }
				primaries.append(xy)
			}
		}
		// A CMYK source never equals an RGB candidate (skcms.cc:1758-1760), and
		// `MaybeCreateProfile` makes no candidate for an Unknown colour space.
		// Skipping CMYK also keeps `xyzD50(bytes:)` off CMYK sources.
		if colorSpace != .unknown, !cmyk {
			let encoding = ICCColorEncoding(
				whitePoint: whitePoint,
				primaries: colorSpace == .gray ? nil : primaries)
			if let transfer = encoding.transferFunction(of: parsed),
				transfer == .pq || transfer == .hlg
			{
				throw .highDynamicRangeTransfer
			}
		}
		self.bytes = bytes
		self.colorSpace = colorSpace
	}

	/// The three s15Fixed16 values of the `XYZ ` tag `name`.
	static func xyz(_ name: String, in tags: [UInt32: ArraySlice<UInt8>]) throws(Rejection)
		-> [Float]
	{
		guard let tag = tags[signature(name)] else {
			throw .missingTag(signature: signature(name))
		}
		guard tag.count >= 20, be32(tag, 0) == signature("XYZ ") else {
			throw .malformedTag(signature: signature(name))
		}
		return (0..<3).map { fixed(tag, 8 + 4 * $0) }
	}

	/// `ColorSpaceFromProfile` (jxl_cms.cc:422-434).
	private static func colorSpace(dataSpace: UInt32) -> ColorSpace {
		switch dataSpace {
		case signature("RGB "), signature("CMYK"): .rgb
		case signature("GRAY"): .gray
		default: .unknown
		}
	}

	/// `skcms_Matrix3x3_invert` (skcms.cc:1912-1967), including its rejection
	/// of a zero determinant or a non-float reciprocal.
	static func invert(_ m: [[Float]]) -> [[Float]]? {
		let (a00, a01, a02) = (Double(m[0][0]), Double(m[1][0]), Double(m[2][0]))
		let (a10, a11, a12) = (Double(m[0][1]), Double(m[1][1]), Double(m[2][1]))
		let (a20, a21, a22) = (Double(m[0][2]), Double(m[1][2]), Double(m[2][2]))
		let determinant =
			(a00 * a11 - a01 * a10) * a22 - (a00 * a12 - a02 * a10) * a21
			+ (a01 * a12 - a02 * a11) * a20
		guard determinant != 0 else { return nil }
		let invdet = 1 / determinant
		guard abs(invdet) <= Double(Float.greatestFiniteMagnitude) else { return nil }
		let b = [
			a00 * a11 - a01 * a10, a00 * a12 - a02 * a10, a01 * a12 - a02 * a11, a20,
			a21, a22,
		].map { $0 * invdet }
		let inverse = [
			[
				a11 * b[5] - a12 * b[4], a12 * b[3] - a10 * b[5],
				a10 * b[4] - a11 * b[3],
			],
			[
				a02 * b[4] - a01 * b[5], a00 * b[5] - a02 * b[3],
				a01 * b[3] - a00 * b[4],
			],
			[b[2], -b[1], b[0]],
		].map { $0.map(Float.init) }
		return inverse.joined().allSatisfy(\.isFinite) ? inverse : nil
	}

	/// libjxl's `kBradford` (jxl_cms_internal.h:72).
	static let bradfordMatrix: [[Float]] = [
		[0.8951, 0.2664, -0.1614],
		[-0.7502, 1.7135, 0.0367],
		[0.0389, -0.0685, 1.0296],
	]

	/// libjxl's `kBradfordInv` (jxl_cms_internal.h:75).
	static let bradfordInverseMatrix: [[Float]] = [
		[0.9869929, -0.1470543, 0.1599627],
		[0.4323053, 0.5183603, 0.0492912],
		[-0.0085287, 0.0400428, 0.9684867],
	]

	/// `CIEXYZFromWhiteCIExy` (jxl_cms_internal.h:235-243).
	static func whiteXYZ(_ white: (x: Double, y: Double)) -> [Float]? {
		guard abs(white.y) >= 1e-12 else { return nil }
		let factor = Double(Float(1 / white.y))
		return [Float(white.x * factor), 1, Float((1 - white.x - white.y) * factor)]
	}

	/// The Bradford adaptation from D50 back to `white` that jxl_cms.cc:481-502
	/// uses when there is no 'chad', or nil where `CIEXYZFromWhiteCIExy`
	/// fails (jxl_cms_internal.h:235-243).
	private static func bradford(toWhite white: (x: Double, y: Double)) -> [[Float]]? {
		guard let whiteXYZ = whiteXYZ(white) else { return nil }
		let d50 = product(bradfordMatrix, [0.96420288, 1.0, 0.82490540])
		let whiteLMS = product(bradfordMatrix, whiteXYZ)
		let scale = (0..<3).map { r in (0..<3).map { r == $0 ? whiteLMS[r] / d50[r] : 0 } }
		return concat(concat(bradfordInverseMatrix, scale), bradfordMatrix)
	}

	/// `MatrixProduct` (jxl_cms.cc:437-445), in its float arithmetic.
	static func product(_ m: [[Float]], _ v: [Float]) -> [Float] {
		m.map { row in (0..<3).reduce(Float(0)) { $0 + row[$1] * v[$1] } }
	}

	private static func concat(_ a: [[Float]], _ b: [[Float]]) -> [[Float]] {
		let columns = (0..<3).map { c in b.map { $0[c] } }
		return a.map { row in product(columns, row) }
	}

	/// `CIExyFromXYZ` (jxl_cms.cc:334-340).
	private static func chromaticity(_ xyz: [Float]) -> (x: Double, y: Double) {
		let factor = 1 / Double(xyz[0] + xyz[1] + xyz[2])
		return (Double(xyz[0]) * factor, Double(xyz[1]) * factor)
	}

	/// Whether `SetWhitePoint`/`SetPrimaries`, then `FromExternal`, accept the
	/// chromaticity: a nonzero, in-range `Customxy` (color_encoding_cms.h:128-136,
	/// 589-615). The named shortcuts lie inside that range, so they change nothing.
	private static func isStorable(_ xy: (x: Double, y: Double)) -> Bool {
		let range: ClosedRange<Float> = -0x20_0000...0x1F_FFFF
		return [xy.x, xy.y].allSatisfy { (v: Double) -> Bool in
			guard abs(v) < 4 else { return false }
			let scaled = Float(v * 1_000_000).rounded(.toNearestOrAwayFromZero)
			return scaled != 0 && range.contains(scaled)
		}
	}

	static func be32(_ bytes: ArraySlice<UInt8>, _ offset: Int) -> UInt32 {
		bytes[bytes.startIndex + offset..<bytes.startIndex + offset + 4].reduce(0) {
			$0 << 8 | UInt32($1)
		}
	}

	static func fixed(_ bytes: ArraySlice<UInt8>, _ offset: Int) -> Float {
		Float(Int32(bitPattern: be32(bytes, offset))) * (1 / 65536)
	}

	static func signature(_ name: String) -> UInt32 {
		name.utf8.reduce(0) { $0 << 8 | UInt32($1) }
	}
}

/// A profile as `skcms_Parse` holds it (skcms.cc:1359-1507, A2B0 before A2B1,
/// B2A0 before B2A1): header and tag checks, the curves, colorants, lookup
/// table and 'cicp' it reads, and the source stages skcms_Transform selects.
/// libjxl parses an embedded profile and each candidate profile it compares
/// that profile with this way.
struct ICCParsedProfile: Sendable {
	/// The header's data colour space signature.
	let dataSpace: UInt32
	/// Each signature's first tag-table entry (skcms.cc:1339-1352).
	let tags: [UInt32: ArraySlice<UInt8>]
	/// The TRCs when skcms sets `has_trc`: r, g and b, or a Gray kTRC three
	/// times (skcms.cc:1421-1452).
	let curves: [ICCCurve]?
	/// The 'cicp' fields, when the profile has a well-formed one.
	let cicp: (primaries: UInt8, transfer: UInt8, matrix: UInt8, fullRange: UInt8)?
	/// What skcms_Transform evaluates with this profile as its source.
	let source: ICCSource

	/// Fails where `skcms_Parse` fails or the result is not `usable_as_src`
	/// (skcms.cc:1354-1357).
	init(_ bytes: [UInt8]) throws(ICCProfile.Rejection) {
		let profile = bytes[...]
		guard bytes.count >= 132 else { throw .truncatedHeader }
		guard ICCProfile.be32(profile, 36) == ICCProfile.signature("acsp") else {
			throw .badSignature
		}
		let size = UInt64(ICCProfile.be32(profile, 0))
		let tagCount = UInt64(ICCProfile.be32(profile, 128))
		guard size <= bytes.count, size >= 132 + 12 * tagCount else {
			throw .invalidDeclaredSize
		}
		guard bytes[8] <= 4 else { throw .unsupportedVersion }
		let dataSpace = ICCProfile.be32(profile, 16)
		let pcs = ICCProfile.be32(profile, 20)
		let connectsThroughXYZ = pcs == ICCProfile.signature("XYZ ")
		guard connectsThroughXYZ || pcs == ICCProfile.signature("Lab ") else {
			throw .unsupportedConnectionSpace
		}
		let illuminant = (0..<3).map { ICCProfile.fixed(profile, 68 + 4 * $0) }
		let d50: [Float] = [0.9642, 1, 0.8249]
		for i in 0..<3 where abs(illuminant[i] - d50[i]) > 0.01 {
			throw .nonD50Illuminant
		}

		var tags: [UInt32: ArraySlice<UInt8>] = [:]
		for entry in stride(from: 132, to: 132 + 12 * Int(tagCount), by: 12) {
			let offset = UInt64(ICCProfile.be32(profile, entry + 4))
			let length = UInt64(ICCProfile.be32(profile, entry + 8))
			guard length >= 4, offset + length <= size else { throw .invalidTagExtent }
			let signature = ICCProfile.be32(profile, entry)
			if tags[signature] == nil {
				tags[signature] = bytes[Int(offset)..<Int(offset + length)]
			}
		}

		let channels = ["r", "g", "b"]
		var curves: [ICCCurve]?
		var toXYZD50: [[Float]]?
		if dataSpace == ICCProfile.signature("GRAY"),
			let kTRC = tags[ICCProfile.signature("kTRC")]
		{
			let curve = try ICCCurve(kTRC)
			curves = [curve, curve, curve]
			if connectsThroughXYZ {
				toXYZD50 = [
					[illuminant[0], 0, 0], [0, illuminant[1], 0],
					[0, 0, illuminant[2]],
				]
			}
		} else {
			if channels.allSatisfy({ tags[ICCProfile.signature($0 + "TRC")] != nil }) {
				curves = try channels.map { name throws(ICCProfile.Rejection) in
					try ICCCurve(tags[ICCProfile.signature(name + "TRC")]!)
				}
			}
			if channels.allSatisfy({ tags[ICCProfile.signature($0 + "XYZ")] != nil }) {
				let colorants = try channels.map {
					name throws(ICCProfile.Rejection) in
					try ICCProfile.xyz(name + "XYZ", in: tags)
				}
				toXYZD50 = (0..<3).map { r in colorants.map { $0[r] } }
			}
		}

		var lookupTable: ICCLookupTable?
		for name in ["A2B0", "A2B1"] {
			guard let tag = tags[ICCProfile.signature(name)] else { continue }
			guard let table = ICCLookupTable(a2b: tag, pcsIsLab: !connectsThroughXYZ)
			else {
				throw .malformedLookupTable(signature: ICCProfile.signature(name))
			}
			lookupTable = table
			break
		}
		for name in ["B2A0", "B2A1"] {
			guard let tag = tags[ICCProfile.signature(name)] else { continue }
			guard ICCLookupTable.isValid(b2a: tag) else {
				throw .malformedLookupTable(signature: ICCProfile.signature(name))
			}
			break
		}

		var cicp: (primaries: UInt8, transfer: UInt8, matrix: UInt8, fullRange: UInt8)?
		if let tag = tags[ICCProfile.signature("cicp")] {
			guard tag.count >= 12,
				ICCProfile.be32(tag, 0) == ICCProfile.signature("cicp")
			else {
				throw .malformedTag(signature: ICCProfile.signature("cicp"))
			}
			cicp = (
				tag[tag.startIndex + 8], tag[tag.startIndex + 9],
				tag[tag.startIndex + 10], tag[tag.startIndex + 11]
			)
		}

		guard lookupTable != nil || (curves != nil && toXYZD50 != nil) else {
			throw .notUsableAsSource
		}
		let source: ICCSource
		if let cicp, cicp.transfer == 16 || cicp.transfer == 18, let toXYZD50 {
			source = .highDynamicRange(
				cicp.transfer == 16 ? .pq : .hlg, toXYZD50: toXYZD50)
		} else if let lookupTable {
			source = .lookupTable(lookupTable)
		} else if let curves, let toXYZD50 {
			source = .matrixTRC(curves: curves, toXYZD50: toXYZD50)
		} else {
			throw .notUsableAsSource
		}

		self.dataSpace = dataSpace
		self.tags = tags
		self.curves = curves
		self.cicp = cicp
		self.source = source
	}
}
