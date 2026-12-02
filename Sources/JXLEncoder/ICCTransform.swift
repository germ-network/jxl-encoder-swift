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
		fatalError("not yet implemented")
	}

	/// Reads the curve at the start of `bytes` and returns it with the bytes it
	/// occupies rounded up to a multiple of 4, as `read_curves` advances
	/// (skcms.cc:888-913).
	static func read(_ bytes: ArraySlice<UInt8>) throws(ICCProfile.Rejection) -> (
		curve: ICCCurve, size: Int
	) {
		fatalError("not yet implemented")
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
		fatalError("not yet implemented")
	}

	/// The op skcms_Transform emits for the curve (skcms.cc:2494-2530): the
	/// `table` op for a table, nothing for the identity, `apply_gamma` for a
	/// pure power with g > 0 (skcms.cc:2484-2487), else `apply_tf`; the last two
	/// mirror negative inputs.
	func callAsFunction(_ x: Float) -> Float {
		fatalError("not yet implemented")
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
