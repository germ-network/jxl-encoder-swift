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
	static func approximatePower(_ x: Float, _ y: Float) -> Float {
		guard x != 0, x != 1 else { return x }
		let bits = Int32(bitPattern: x.bitPattern)
		let m = Float(bitPattern: UInt32(bitPattern: bits) & 0x007F_FFFF | 0x3F00_0000)
		let log2 =
			Float(bits) * (1 / Float(1 << 23)) - 124.225514990 - 1.498030302 * m
			- 1.725879990 / (0.3520887068 + m)
		return approximateExp2(log2 * y)
	}

	/// skcms's `approx_exp2` (Transform_inl.h:269-278).
	private static func approximateExp2(_ x: Float) -> Float {
		let fraction = x - x.rounded(.down)
		let exponentBits =
			Float(1 << 23)
			* (x + 121.274057500 - 1.490129070 * fraction + 27.728023300
				/ (4.84252568 - fraction))
		let clamped = min(max(exponentBits, 0), Float(0x7F80_0000))
		return Float(bitPattern: UInt32(bitPattern: Int32(clamped)))
	}

	/// skcms's `approx_exp` (Transform_inl.h:285-288).
	private static func approximateExp(_ x: Float) -> Float {
		approximateExp2(1.4426950408889634074 * x)
	}

	/// Scalar `log2f_` (skcms.cc:44-59).
	private static func scalarLog2(_ x: Float) -> Float {
		let bits = Int32(bitPattern: x.bitPattern)
		let e = Float(bits) * (1 / Float(1 << 23))
		let m = Float(bitPattern: UInt32(bitPattern: bits) & 0x007F_FFFF | 0x3F00_0000)
		return e - 124.225514990 - 1.498030302 * m - 1.725879990 / (0.3520887068 + m)
	}

	/// Scalar `exp2f_` (skcms.cc:65-90).
	private static func scalarExp2(_ x: Float) -> Float {
		if x > 128 { return .infinity }
		if x < -127 { return 0 }
		let fraction = x - x.rounded(.down)
		let fbits =
			Float(1 << 23)
			* (x + 121.274057500 - 1.490129070 * fraction + 27.728023300
				/ (4.84252568 - fraction))
		if fbits >= Float(Int32.max) { return .infinity }
		if fbits < 0 { return 0 }
		return Float(bitPattern: UInt32(bitPattern: Int32(fbits)))
	}

	/// Scalar `powf_` (skcms.cc:93-101) used to scale the PQ constants.
	private static func scalarPower(_ x: Float, _ y: Float) -> Float {
		if x <= 0 { return 0 }
		if x == 1 { return 1 }
		return scalarExp2(scalarLog2(x) * y)
	}

	/// `set_reference_pq_ish_trc` (skcms.cc:2618-2631).
	private static let pqConstants:
		(a: Float, b: Float, c: Float, d: Float, e: Float, f: Float) =
			{
				let f = Float(8192) / 1305
				let ws = scalarPower(Float(10000) / 203, 1 / f)
				return (
					ws * (Float(-107) / 128), ws * 1, Float(32) / 2523,
					Float(2413) / 128,
					Float(-2392) / 128, f
				)
			}()

	/// `apply_pq` (Transform_inl.h:321-331).
	static func evaluatePQ(_ x: Float) -> Float {
		let (a, b, c, d, e, f) = pqConstants
		let sign = x.bitPattern & 0x8000_0000
		let magnitude = Float(bitPattern: x.bitPattern ^ sign)
		let xc = approximatePower(magnitude, c)
		let rawNumerator = a + b * xc
		let numerator = rawNumerator < 0 ? 0 : rawNumerator
		let value = approximatePower(numerator / (d + e * xc), f)
		return Float(bitPattern: sign | value.bitPattern)
	}

	/// `set_sdr_hlg_ish_trc` and `apply_hlg` (skcms.cc:2633-2641,
	/// Transform_inl.h:333-345).
	static func evaluateHLG(_ x: Float) -> Float {
		let (r, g, a, b, c): (Float, Float, Float, Float, Float) = (
			2, 2, 1 / 0.17883277, 0.28466892, 0.55991073
		)
		let k = (Float(1) / 12 - 1) + 1
		let sign = x.bitPattern & 0x8000_0000
		let magnitude = Float(bitPattern: x.bitPattern ^ sign)
		let value =
			magnitude * r <= 1
			? approximatePower(magnitude * r, g)
			: approximateExp((magnitude - c) * a) + b
		return k * Float(bitPattern: sign | value.bitPattern)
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
		guard let table = Self.read(tag, .a2b, pcsIsLab: pcsIsLab) else { return nil }
		self = table
	}

	/// Whether `read_b2a` (skcms.cc:1281-1303) accepts an 'mft1', 'mft2' or
	/// 'mBA ' tag. skcms never evaluates a B2A for a source profile, but a
	/// malformed one fails the whole parse. The connection space only scales
	/// an mBA matrix (skcms.cc:1112), so it never changes validity.
	static func isValid(b2a tag: ArraySlice<UInt8>) -> Bool {
		read(tag, .b2a, pcsIsLab: true) != nil
	}

	private init(
		inputCurves: [ICCCurve] = [], gridPoints: [Int] = [], grid: [Float] = [],
		matrixCurves: [ICCCurve] = [], matrix: [[Float]] = [], outputCurves: [ICCCurve],
		pcsIsLab: Bool
	) {
		self.inputCurves = inputCurves.map { $0.canonicalized() }
		self.gridPoints = gridPoints
		self.grid = grid
		self.matrixCurves = matrixCurves.map { $0.canonicalized() }
		self.matrix = matrix
		self.outputCurves = outputCurves.map { $0.canonicalized() }
		self.pcsIsLab = pcsIsLab
	}

	/// A B2A tag's tables fill the same fields, named for the A2B layout, so
	/// that `isValid(b2a:)` runs the same checks.
	private enum Direction { case a2b, b2a }

	/// `read_a2b` and `read_b2a`: the tag dispatch of skcms.cc:1256-1303.
	private static func read(
		_ tag: ArraySlice<UInt8>, _ direction: Direction, pcsIsLab: Bool
	) -> ICCLookupTable? {
		guard tag.count >= 4 else { return nil }
		switch ICCProfile.be32(tag, 0) {
		case ICCProfile.signature("mft1"):
			return readMFT(tag, direction, wide: false, pcsIsLab: pcsIsLab)
		case ICCProfile.signature("mft2"):
			return readMFT(tag, direction, wide: true, pcsIsLab: pcsIsLab)
		case ICCProfile.signature(direction == .a2b ? "mAB " : "mBA "):
			return readMAB(tag, direction, pcsIsLab: pcsIsLab)
		default: return nil
		}
	}

	/// The channel counts a tag states, where the direction accepts them
	/// (skcms.cc:722-786, 936-955, 1063-1081).
	private static func channels(
		_ tag: ArraySlice<UInt8>, _ direction: Direction, minimumInputs: Int
	) -> (inputs: Int, outputs: Int)? {
		let inputs = Int(tag[tag.startIndex + 8])
		let outputs = Int(tag[tag.startIndex + 9])
		switch direction {
		case .a2b:
			return outputs == 3 && minimumInputs...4 ~= inputs ? (inputs, outputs) : nil
		case .b2a: return inputs == 3 && 3...4 ~= outputs ? (inputs, outputs) : nil
		}
	}

	/// `count` samples of `width` bytes from `offset`, scaled as skcms loads
	/// them (Transform_inl.h:596-606): 8-bit by 1/255, big-endian 16-bit by
	/// 1/65535.
	private static func samples(
		_ tag: ArraySlice<UInt8>, at offset: Int, count: Int, width: Int
	) -> [Float] {
		let start = tag.startIndex + offset
		return (0..<count).map { i in
			if width == 1 { return Float(tag[start + i]) * (1 / 255) }
			let value = UInt16(tag[start + 2 * i]) << 8 | UInt16(tag[start + 2 * i + 1])
			return Float(value) * (1 / 65535)
		}
	}

	/// `read_tag_mft1` and `read_tag_mft2` with `read_mft_common` and
	/// `init_tables` (skcms.cc:711-886). The tag's own matrix is ignored.
	private static func readMFT(
		_ tag: ArraySlice<UInt8>, _ direction: Direction, wide: Bool, pcsIsLab: Bool
	) -> ICCLookupTable? {
		let header = wide ? 52 : 48
		guard tag.count >= header,
			let (inputs, outputs) = channels(tag, direction, minimumInputs: 1)
		else { return nil }
		let gridPoints = Int(tag[tag.startIndex + 10])
		guard gridPoints >= 2 else { return nil }
		var inputEntries = 256
		var outputEntries = 256
		if wide {
			inputEntries =
				Int(tag[tag.startIndex + 48]) << 8 | Int(tag[tag.startIndex + 49])
			outputEntries =
				Int(tag[tag.startIndex + 50]) << 8 | Int(tag[tag.startIndex + 51])
			guard 2...4096 ~= inputEntries, 2...4096 ~= outputEntries else {
				return nil
			}
		}
		let width = wide ? 2 : 1
		let inputBytes = inputs * inputEntries * width
		let outputBytes = outputs * outputEntries * width
		var gridSize = UInt64(outputs * width)
		for _ in 0..<inputs { gridSize *= UInt64(gridPoints) }
		guard
			UInt64(tag.count - header) >= UInt64(inputBytes) + gridSize
				+ UInt64(outputBytes)
		else { return nil }
		func curves(_ count: Int, _ entries: Int, from offset: Int) -> [ICCCurve] {
			(0..<count).map { i in
				ICCCurve(
					table: samples(
						tag, at: offset + i * entries * width,
						count: entries, width: width))
			}
		}
		return ICCLookupTable(
			inputCurves: curves(inputs, inputEntries, from: header),
			gridPoints: [Int](repeating: gridPoints, count: inputs),
			grid: samples(
				tag, at: header + inputBytes, count: Int(gridSize) / width,
				width: width),
			outputCurves: curves(
				outputs, outputEntries, from: header + inputBytes + Int(gridSize)),
			pcsIsLab: pcsIsLab)
	}

	/// `read_curves` (skcms.cc:888-913): `count` curves one after another from
	/// `offset`.
	private static func readCurves(
		_ tag: ArraySlice<UInt8>, at offset: UInt64, count: Int
	) -> [ICCCurve]? {
		var offset = offset
		var curves: [ICCCurve] = []
		for _ in 0..<count {
			guard offset <= UInt64(tag.count),
				let (curve, size) = try? ICCCurve.read(
					tag[(tag.startIndex + Int(offset))...])
			else { return nil }
			offset += UInt64(size)
			guard offset <= UInt64(UInt32.max) else { return nil }
			curves.append(curve)
		}
		return curves
	}

	/// `read_tag_mab` and `read_tag_mba` (skcms.cc:936-1183). Only the A2B
	/// direction's matrix scale and stage skipping are used afterwards.
	private static func readMAB(
		_ tag: ArraySlice<UInt8>, _ direction: Direction, pcsIsLab: Bool
	) -> ICCLookupTable? {
		guard tag.count >= 32,
			let (inputs, outputs) = channels(tag, direction, minimumInputs: 0)
		else { return nil }
		let offsets = (0..<5).map { UInt64(ICCProfile.be32(tag, 12 + 4 * $0)) }
		let (bOffset, matrixOffset, mOffset, clutOffset, aOffset) = (
			offsets[0], offsets[1], offsets[2], offsets[3], offsets[4]
		)
		let size = UInt64(tag.count)
		guard bOffset != 0, let outputCurves = readCurves(tag, at: bOffset, count: 3)
		else { return nil }

		var matrixCurves: [ICCCurve] = []
		var matrix: [[Float]] = []
		if mOffset != 0 {
			guard matrixOffset != 0,
				let curves = readCurves(tag, at: mOffset, count: 3),
				size >= matrixOffset + 48
			else { return nil }
			matrixCurves = curves
			let factor: Float = pcsIsLab ? 1 : 65535 / 32768
			let at = tag.startIndex + Int(matrixOffset)
			let values = (0..<12).map { factor * ICCProfile.fixed(tag[at...], 4 * $0) }
			matrix = (0..<3).map {
				[
					values[3 * $0], values[3 * $0 + 1], values[3 * $0 + 2],
					values[9 + $0],
				]
			}
		} else if matrixOffset != 0 {
			return nil
		}

		var inputCurves: [ICCCurve] = []
		var gridPoints: [Int] = []
		var grid: [Float] = []
		if aOffset != 0 {
			let aCount = direction == .a2b ? inputs : outputs
			guard clutOffset != 0,
				let curves = readCurves(tag, at: aOffset, count: aCount),
				size >= clutOffset + 20
			else { return nil }
			let clut = tag.startIndex + Int(clutOffset)
			let width = Int(tag[clut + 16])
			guard width == 1 || width == 2 else { return nil }
			let points = (0..<inputs).map { Int(tag[clut + $0]) }
			guard points.allSatisfy({ $0 >= 2 }) else { return nil }
			let gridSize = points.reduce(UInt64(outputs * width)) { $0 * UInt64($1) }
			guard size >= clutOffset + 20 + gridSize else { return nil }
			if inputs > 0 {
				inputCurves = curves
				gridPoints = points
				grid = samples(
					tag, at: Int(clutOffset) + 20, count: Int(gridSize) / width,
					width: width)
			}
		} else {
			guard clutOffset == 0, inputs == outputs else { return nil }
		}
		return ICCLookupTable(
			inputCurves: inputCurves, gridPoints: gridPoints, grid: grid,
			matrixCurves: matrixCurves, matrix: matrix, outputCurves: outputCurves,
			pcsIsLab: pcsIsLab)
	}

	/// The A2B stages of skcms_Transform (skcms.cc:2859-2885) applied to four
	/// channels: A curves, a clamp, the CLUT, M curves, the matrix, B curves,
	/// then Lab to XYZ for a Lab connection space (Transform_inl.h:1143-1162).
	func callAsFunction(_ channels: [Float]) -> [Float] {
		var (r, g, b) = (channels[0], channels[1], channels[2])
		if !inputCurves.isEmpty {
			var inputs = (0..<inputCurves.count).map { inputCurves[$0](channels[$0]) }
			inputs += channels[inputCurves.count...]
			inputs = inputs.map { max(0, min($0, 1)) }
			(r, g, b) = interpolate(inputs)
		}
		if !matrixCurves.isEmpty {
			(r, g, b) = (matrixCurves[0](r), matrixCurves[1](g), matrixCurves[2](b))
			if matrix.map({ $0.map(\.bitPattern) }) != Self.identity {
				let m = matrix
				(r, g, b) = (
					m[0][0] * r + m[0][1] * g + m[0][2] * b + m[0][3],
					m[1][0] * r + m[1][1] * g + m[1][2] * b + m[1][3],
					m[2][0] * r + m[2][1] * g + m[2][2] * b + m[2][3]
				)
			}
		}
		(r, g, b) = (outputCurves[0](r), outputCurves[1](g), outputCurves[2](b))
		guard pcsIsLab else { return [r, g, b] }

		let lightness = r * 100
		let chromaA = g * 255 - 128
		let chromaB = b * 255 - 128
		let y = (lightness + 16) * (1 / 116)
		let x = y + chromaA * (1 / 500)
		let z = y - chromaB * (1 / 200)
		func f(_ t: Float) -> Float {
			t * t * t > 0.008856 ? t * t * t : (t - 16 / 116) * (1 / 7.787)
		}
		return [f(x) * 0.9642, f(y), f(z) * 0.8249]
	}

	private static let identity: [[UInt32]] = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0]]
		.map { $0.map { Float($0).bitPattern } }

	/// The `clut` stage of skcms_Transform (Transform_inl.h:685-770): multilinear
	/// interpolation with the last input varying fastest, summing the corners of
	/// the cell from the origin in skcms's weight-multiplication order.
	private func interpolate(_ inputs: [Float]) -> (Float, Float, Float) {
		let dimensions = gridPoints.count
		var index = [Int](repeating: 0, count: 8)
		var weight = [Float](repeating: 0, count: 8)
		var stride = 1
		for i in (0..<dimensions).reversed() {
			let x = inputs[i] * Float(gridPoints[i] - 1)
			let low = Int(x)
			let high = Int(Float(bitPattern: (x + 1).bitPattern - 1))
			index[i] = low * stride
			index[i + 4] = high * stride
			stride *= gridPoints[i]
			let t = x - Float(low)
			weight[i] = 1 - t
			weight[i + 4] = t
		}
		var (r, g, b): (Float, Float, Float) = (0, 0, 0)
		for corner in 0..<(1 << dimensions) {
			var at = index[(corner & 1) * 4]
			var w = weight[(corner & 1) * 4]
			if dimensions > 3 {
				at += index[3 + (corner & 8) / 2]
				w *= weight[3 + (corner & 8) / 2]
			}
			if dimensions > 2 {
				at += index[2 + (corner & 4)]
				w *= weight[2 + (corner & 4)]
			}
			if dimensions > 1 {
				at += index[1 + (corner & 2) * 2]
				w *= weight[1 + (corner & 2) * 2]
			}
			r += w * grid[3 * at]
			g += w * grid[3 * at + 1]
			b += w * grid[3 * at + 2]
		}
		return (r, g, b)
	}
}

/// The source stages skcms_Transform selects for a profile (skcms.cc:2852-2893):
/// a PQ or HLG 'cicp' with colorants first, then A2B, then the matrix and TRCs.
enum ICCSource: Equatable, Sendable {
	/// Three TRCs and the colorant matrix; a Gray kTRC repeated three times
	/// with the diagonal of the header illuminant (skcms.cc:1421-1437).
	case matrixTRC(curves: [ICCCurve], toXYZD50: [[Float]])
	case lookupTable(ICCLookupTable)
	/// A 'cicp' naming PQ or HLG, which skcms evaluates with its own curve in
	/// place of the TRCs, through the colorant matrix (skcms.cc:2618-2642).
	case highDynamicRange(HighDynamicRangeTransfer, toXYZD50: [[Float]])

	enum HighDynamicRangeTransfer: Equatable, Sendable {
		/// `set_reference_pq_ish_trc`: 1.0 is 10000/203 of SDR white.
		case pq
		/// `set_sdr_hlg_ish_trc`, then `hlg_ootf_scale` in XYZ.
		case hlg
	}

	/// The inverse skcms computes of the XYZD50 destination's identity matrix.
	private static let destinationFromXYZ = ICCProfile.invert([
		[1, 0, 0], [0, 1, 0], [0, 0, 1],
	])!

	/// The XYZD50 value skcms_Transform produces from one RGB_fff opaque pixel
	/// to the XYZD50 profile in RGB_fff: CMYK inputs inverted with K = 0, other
	/// inputs with the fourth channel 1, then the identity XYZD50 matrix skcms
	/// still multiplies through after an A2B, and no final clamp
	/// (skcms.cc:2819-2828, 2953-2986).
	func xyzD50(_ rgb: [Float], cmyk: Bool) -> [Float] {
		let channels: [Float] = cmyk ? rgb.map { 1 - $0 } + [0] : rgb + [1]
		switch self {
		case .matrixTRC(let curves, let toXYZD50):
			return ICCProfile.product(
				toXYZD50, (0..<3).map { curves[$0](channels[$0]) })
		case .highDynamicRange(let transfer, let toXYZD50):
			switch transfer {
			case .pq:
				return ICCProfile.product(
					toXYZD50, (0..<3).map { ICCCurve.evaluatePQ(channels[$0]) })
			case .hlg:
				var xyz = ICCProfile.product(
					toXYZD50, (0..<3).map { ICCCurve.evaluateHLG(channels[$0]) }
				)
				let y =
					-0.02831655 * xyz[0] + 1.00995452 * xyz[1]
					+ 0.02102382 * xyz[2]
				let ySign = y.bitPattern & 0x8000_0000
				let yScale = Float(
					bitPattern: ySign
						| ICCCurve.approximatePower(
							Float(bitPattern: y.bitPattern ^ ySign), 0.2
						).bitPattern)
				let scale = Float(1000) / 203
				xyz = xyz.map { ($0 * yScale) * scale }
				return ICCProfile.product(Self.destinationFromXYZ, xyz)
			}
		case .lookupTable(let table):
			let xyz = table(channels)
			let m = Self.destinationFromXYZ
			return (0..<3).map {
				m[$0][0] * xyz[0] + m[$0][1] * xyz[1] + m[$0][2] * xyz[2]
			}
		}
	}
}

extension ICCSource {
	/// The bytes skcms_Transform writes converting `pixels`, RGB_888 triples, to
	/// the XYZD50 profile in RGB_888: each byte times `1/255`, this source's
	/// stages, a clamp to 0...1, then `(v * 255 + 0.5)` truncated
	/// (Transform_inl.h:129, 871-894, 1088-1093, 1324-1344). Never called for a
	/// CMYK source, which `skcms_ApproximatelyEqualProfiles` never compares
	/// with an RGB or Gray one.
	func xyzD50(bytes pixels: [UInt8]) -> [UInt8] {
		precondition(pixels.count.isMultiple(of: 3))
		let scale = Float(1) / 255
		var out: [UInt8] = []
		out.reserveCapacity(pixels.count)
		for i in stride(from: 0, to: pixels.count, by: 3) {
			let rgb = [
				Float(pixels[i]) * scale,
				Float(pixels[i + 1]) * scale,
				Float(pixels[i + 2]) * scale,
			]
			for v in xyzD50(rgb, cmyk: false) {
				let min1 = v > 1 ? 1 : v
				let clamped = 0 < min1 ? min1 : 0
				out.append(UInt8(Int32(clamped * 255 + 0.5)))
			}
		}
		return out
	}

	/// `skcms_ApproximatelyEqualProfiles` (skcms.cc:1741-1796) for two
	/// non-CMYK sources: the 252 bytes of `skcms_252_random_bytes` through
	/// each, every output byte within 1 of the other's.
	func isApproximatelyEqual(to other: ICCSource) -> Bool {
		if self == other { return true }
		let a = xyzD50(bytes: Self.randomBytes)
		let b = other.xyzD50(bytes: Self.randomBytes)
		return zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 1 }
	}

	/// skcms's `skcms_252_random_bytes` (skcms.cc:1722-1739).
	static let randomBytes: [UInt8] = [
		8, 179, 128, 204, 253, 38, 134, 184, 68, 102, 32, 138, 99, 39, 169, 215,
		119, 26, 3, 223, 95, 239, 52, 132, 114, 74, 81, 234, 97, 116, 244, 205, 30,
		154, 173, 12, 51, 159, 122, 153, 61, 226, 236, 178, 229, 55, 181, 220, 191,
		194, 160, 126, 168, 82, 131, 18, 180, 245, 163, 22, 246, 69, 235, 252, 57,
		108, 14, 6, 152, 240, 255, 171, 242, 20, 227, 177, 238, 96, 85, 16, 211,
		70, 200, 149, 155, 146, 127, 145, 100, 151, 109, 19, 165, 208, 195, 164,
		137, 254, 182, 248, 64, 201, 45, 209, 5, 147, 207, 210, 113, 162, 83, 225,
		9, 31, 15, 231, 115, 37, 58, 53, 24, 49, 197, 56, 120, 172, 48, 21, 214,
		129, 111, 11, 50, 187, 196, 34, 60, 103, 71, 144, 47, 203, 77, 80, 232,
		140, 222, 250, 206, 166, 247, 139, 249, 221, 72, 106, 27, 199, 117, 54,
		219, 135, 118, 40, 79, 41, 251, 46, 93, 212, 92, 233, 148, 28, 121, 63,
		123, 158, 105, 59, 29, 42, 143, 23, 0, 107, 176, 87, 104, 183, 156, 193,
		189, 90, 188, 65, 190, 17, 198, 7, 186, 161, 1, 124, 78, 125, 170, 133,
		174, 218, 67, 157, 75, 101, 89, 217, 62, 33, 141, 228, 25, 35, 91, 230, 4,
		2, 13, 73, 86, 167, 237, 84, 243, 44, 185, 66, 130, 110, 150, 142, 216, 88,
		112, 36, 224, 136, 202, 76, 94, 98, 175, 213,
	]
}
