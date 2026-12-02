//
//  ICCTransform.swift
//  JXLEncoder
//
//  The part of skcms (third_party/skcms) that libjxl's IdentifyPrimaries
//  (lib/jxl/cms/jxl_cms.cc:473-519) runs: the curve, lookup-table and matrix
//  readers of `skcms_ParseWithA2BPriority`, and `skcms_Transform` from a
//  source profile to XYZD50 in RGB_fff, as its scalar pipeline evaluates it.
//

/// A tone curve as skcms holds it after `read_curve` (skcms.cc:696-710) or an
/// mft table read (skcms.cc:792-844): a parametric function, or a table of two
/// or more entries already scaled to 0...1.
struct ICCCurve: Equatable, Sendable {
	var g: Float = 1, a: Float = 1, b: Float = 0, c: Float = 0, d: Float = 0,
		e: Float = 0, f: Float = 0
	/// Entries scaled as skcms loads them: an 8-bit entry times `1/255`, a
	/// 16-bit entry times `1/65535` (Transform_inl.h:596-606).
	var table: [Float] = []

	/// A 'para' or 'curv' tag, as `read_curve` reads it.
	init(_ tag: ArraySlice<UInt8>) throws(ICCProfile.Rejection) {
		self = try Self.parse(tag).curve
	}

	/// Reads the curve at the start of `bytes` and returns it with the bytes it
	/// occupies rounded up to a multiple of 4, as `read_curves` advances
	/// (skcms.cc:888-913).
	static func read(_ bytes: ArraySlice<UInt8>) throws(ICCProfile.Rejection) -> (
		curve: ICCCurve, size: Int
	) {
		let (curve, size) = try parse(bytes)
		return (curve, (size + 3) & ~3)
	}

	private static func parse(_ tag: ArraySlice<UInt8>) throws(ICCProfile.Rejection) -> (
		curve: ICCCurve, size: Int
	) {
		guard tag.count >= 4 else { throw .unsupportedCurveType }
		var curve = ICCCurve(table: [])
		let size: Int
		switch ICCProfile.be32(tag, 0) {
		case ICCProfile.signature("para"): size = try curve.readParametric(tag)
		case ICCProfile.signature("curv"): size = try curve.readSampled(tag)
		default: throw .unsupportedCurveType
		}
		return (curve, size)
	}

	/// An mft input or output table.
	init(table: [Float]) {
		self.table = table
	}

	/// The curve `canonicalize_identity` (skcms.cc:1240-1254) makes of this
	/// one: the identity parametric curve when every table entry lies within
	/// `1/(2N)` of the line `fit_linear` finds with slope exactly 1 and
	/// intercept exactly 0, else this curve unchanged.
	func canonicalized() -> ICCCurve {
		let count = table.count
		guard count >= 2 else { return self }
		let dx = 1 / Float(count - 1)
		let tolerance = 1 / Float(2 * count)
		let f = evaluateTable(0)
		var linearPoints = 1
		var c: Float = 0
		var slopeMin = -Float.infinity
		var slopeMax = Float.infinity
		for i in 1..<count {
			let x = Float(i) * dx
			let y = evaluateTable(x)
			let slopeMaxI = (y + tolerance - f) / x
			let slopeMinI = (y - tolerance - f) / x
			if slopeMaxI < slopeMin || slopeMax < slopeMinI { break }
			slopeMax = slopeMax < slopeMaxI ? slopeMax : slopeMaxI
			slopeMin = slopeMin > slopeMinI ? slopeMin : slopeMinI
			let slope = (y - f) / x
			if slopeMin <= slope && slope <= slopeMax {
				linearPoints = i + 1
				c = slope
			}
		}
		return linearPoints == count && c == 1 && f == 0 ? ICCCurve(table: []) : self
	}

	/// The op skcms_Transform emits for the curve (skcms.cc:2494-2530): the
	/// `table` op for a table, nothing for the identity, `apply_gamma` for a
	/// pure power with g > 0 (skcms.cc:2484-2487), else `apply_tf`; the last two
	/// mirror negative inputs.
	func callAsFunction(_ x: Float) -> Float {
		if !table.isEmpty { return evaluateTable(x) }
		let sign = x.bitPattern & 0x8000_0000
		let magnitude = Float(bitPattern: x.bitPattern ^ sign)
		let value: Float
		if g > 0 && a == 1 && b == 0 && c == 0 && d == 0 && e == 0 && f == 0 {
			if g == 1 { return x }
			value = Self.approximatePower(magnitude, g)
		} else if magnitude < d {
			value = c * magnitude + f
		} else {
			value = Self.approximatePower(a * magnitude + b, g) + e
		}
		return Float(bitPattern: sign | value.bitPattern)
	}

	/// The `table` op of skcms_Transform (Transform_inl.h:617-639).
	private func evaluateTable(_ x: Float) -> Float {
		let index = max(0, min(x, 1)) * Float(table.count - 1)
		let low = Int(index)
		let high = Int(Float(bitPattern: (index + 1).bitPattern - 1))
		let (l, h) = (table[low], table[high])
		return l + (h - l) * (index - Float(low))
	}

	/// `read_curve_curv` (skcms.cc:653-692): zero entries are the identity, one
	/// is a u8.8 gamma, more are a table. Returns the bytes used.
	private mutating func readSampled(_ tag: ArraySlice<UInt8>) throws(ICCProfile.Rejection)
		-> Int
	{
		guard tag.count >= 12 else { throw .truncatedSampledCurve }
		let count = Int(ICCProfile.be32(tag, 8))
		let size = 12 + 2 * UInt64(count)
		guard UInt64(tag.count) >= size else { throw .truncatedSampledCurve }
		let entries = (0..<count).map { i -> UInt16 in
			let at = tag.startIndex + 12 + 2 * i
			return UInt16(tag[at]) << 8 | UInt16(tag[at + 1])
		}
		if count >= 2 {
			table = entries.map { Float($0) * (1 / 65535) }
		} else if count == 1 {
			g = Float(entries[0]) * (1 / 256)
		}
		return Int(size)
	}

	/// `read_curve_para` (skcms.cc:577-644). Returns the bytes used.
	private mutating func readParametric(_ tag: ArraySlice<UInt8>) throws(ICCProfile.Rejection)
		-> Int
	{
		guard tag.count >= 12 else { throw .truncatedParametricCurve }
		let type = Int(tag[tag.startIndex + 8]) << 8 | Int(tag[tag.startIndex + 9])
		guard type <= 4 else { throw .unsupportedParametricType }
		let count = [1, 3, 4, 5, 7][type]
		guard tag.count >= 12 + 4 * count else { throw .truncatedParametricCurve }
		let p = (0..<count).map { ICCProfile.fixed(tag, 12 + 4 * $0) }
		g = p[0]
		if type == 1 || type == 2 {
			guard p[1] != 0 else { throw .invalidParametricCurve }
			(a, b, d) = (p[1], p[2], -p[2] / p[1])
			if type == 2 { (e, f) = (p[3], p[3]) }
		} else if type >= 3 {
			(a, b, c, d) = (p[1], p[2], p[3], p[4])
			if type == 4 { (e, f) = (p[5], p[6]) }
		}
		// skcms also requires a finite sum of the parameters, which s15.16
		// inputs always give (skcms.cc:179).
		guard a >= 0, c >= 0, d >= 0, g >= 0, a * d + b >= 0 else {
			throw .invalidParametricCurve
		}
		return 12 + 4 * count
	}

	/// skcms's `approx_pow` (Transform_inl.h:250-283), which skcms_Transform
	/// evaluates the curve with.
	private static func approximatePower(_ x: Float, _ y: Float) -> Float {
		guard x != 0, x != 1 else { return x }
		let bits = Int32(bitPattern: x.bitPattern)
		let m = Float(bitPattern: UInt32(bitPattern: bits) & 0x007F_FFFF | 0x3F00_0000)
		let log2 =
			Float(bits) * (1 / Float(1 << 23)) - 124.225514990 - 1.498030302 * m
			- 1.725879990 / (0.3520887068 + m)
		let p = log2 * y
		let fraction = p - p.rounded(.down)
		let exponentBits =
			Float(1 << 23)
			* (p + 121.274057500 - 1.490129070 * fraction + 27.728023300
				/ (4.84252568 - fraction))
		let clamped = min(max(exponentBits, 0), Float(0x7F80_0000))
		return Float(bitPattern: UInt32(bitPattern: Int32(clamped)))
	}
}

/// An A2B lookup table as skcms holds it after `read_a2b` (skcms.cc:1256-1278).
struct ICCLookupTable: Equatable, Sendable {
	/// The A curves. Empty means no A-curve or CLUT stage.
	var inputCurves: [ICCCurve]
	/// Grid points per input, the first input slowest.
	var gridPoints: [Int]
	/// Three outputs per grid point, scaled as skcms loads them.
	var grid: [Float]
	/// The M curves. Empty means no M-curve or matrix stage.
	var matrixCurves: [ICCCurve]
	/// Three rows of three coefficients and an offset.
	var matrix: [[Float]]
	/// The B curves.
	var outputCurves: [ICCCurve]
	/// Whether the connection space is Lab, so the output converts to XYZ.
	var pcsIsLab: Bool

	/// An 'mft1', 'mft2' or 'mAB ' tag as `read_a2b` reads it, with each table
	/// curve canonicalized, or nil where `read_a2b` fails.
	init?(a2b tag: ArraySlice<UInt8>, pcsIsLab: Bool) {
		fatalError("not yet implemented")
	}

	/// Whether `read_b2a` (skcms.cc:1281-1303) accepts an 'mft1', 'mft2' or
	/// 'mBA ' tag. skcms never evaluates a B2A for a source profile, but a
	/// malformed one fails the whole parse. The connection space only scales
	/// an mBA matrix (skcms.cc:1112), so it never changes validity.
	static func isValid(b2a tag: ArraySlice<UInt8>) -> Bool {
		fatalError("not yet implemented")
	}

	/// The A2B stages of skcms_Transform (skcms.cc:2859-2885) applied to four
	/// channels: A curves, a clamp, the CLUT, M curves, the matrix, B curves,
	/// then Lab to XYZ for a Lab connection space (Transform_inl.h:1143-1162).
	func callAsFunction(_ channels: [Float]) -> [Float] {
		fatalError("not yet implemented")
	}
}

/// The source stages skcms_Transform selects for a profile (skcms.cc:2852-2893),
/// with A2B taking precedence over the matrix and TRCs.
enum ICCSource: Equatable, Sendable {
	case matrixTRC(curves: [ICCCurve], toXYZD50: [[Float]])
	case lookupTable(ICCLookupTable)

	/// The XYZD50 value skcms_Transform produces from one RGB_fff opaque pixel
	/// to the XYZD50 profile in RGB_fff: CMYK inputs inverted with K = 0, other
	/// inputs with the fourth channel 1, then the identity XYZD50 matrix skcms
	/// still multiplies through after an A2B, and no final clamp
	/// (skcms.cc:2819-2828, 2953-2986).
	func xyzD50(_ rgb: [Float], cmyk: Bool) -> [Float] {
		fatalError("not yet implemented")
	}
}
