//
//  ICCColorEncoding.swift
//  JXLEncoder
//
//  libjxl's `ColorEncoding` white-point, primary and gamma snapping,
//  `MaybeCreateProfile` candidate construction and `DetectTransferFunction`
//  (lib/jxl/cms/color_encoding_cms.h, jxl_cms_internal.h, jxl_cms.cc).
//

import Foundation

/// A colour encoding in libjxl's form, used to generate candidate profiles for
/// `DetectTransferFunction` (lib/jxl/cms/jxl_cms.cc:540-583) from an embedded
/// profile's unadapted white point and primaries.
struct ICCColorEncoding: Equatable, Sendable {
	let whitePoint: WhitePoint
	/// Nil for Gray, which has no primaries. libjxl's Unknown colour space
	/// never matches a candidate, because `MaybeCreateProfile` fails for it.
	let primaries: Primaries?

	/// x and y as `Customxy` stores them, in millionths.
	struct Chromaticity: Equatable, Sendable {
		let x: Int32
		let y: Int32
	}

	enum WhitePoint: Equatable, Sendable {
		case d65, e, dci
		case custom(Chromaticity)
	}

	enum Primaries: Equatable, Sendable {
		case sRGB, bt2100, p3
		case custom(red: Chromaticity, green: Chromaticity, blue: Chromaticity)
	}

	/// libjxl's transfer functions in the order `DetectTransferFunction` tries
	/// them: the gamma pre-check, then `Values<TransferFunction>` without
	/// Unknown (lib/jxl/cms/color_encoding_cms.h:76-85).
	enum TransferFunction: Equatable, Sendable {
		/// `CustomTransferFunction`'s stored gamma, `roundf(g * 1e7)`.
		case gamma(tenMillionths: UInt32)
		case bt709, linear, sRGB, pq, dci, hlg

		/// The enum candidates in `Values<TransferFunction>` order.
		static let detectionOrder: [TransferFunction] = [
			.bt709, .linear, .sRGB, .pq, .dci, .hlg,
		]

		/// `CustomTransferFunction::SetGamma`
		/// (lib/jxl/cms/color_encoding_cms.h:251-271): nil outside
		/// [1/8192, 1], Linear or DCI within 1e-3 of 1 or 1/2.6, else a gamma.
		init?(gamma: Double) {
			guard gamma >= 1.0 / 8192, gamma <= 1 else { return nil }
			if ICCColorEncoding.approxEq(gamma, 1) {
				self = .linear
			} else if ICCColorEncoding.approxEq(gamma, 1.0 / 2.6) {
				self = .dci
			} else {
				self = .gamma(
					tenMillionths: UInt32(
						Float(gamma * 10_000_000).rounded(
							.toNearestOrAwayFromZero)))
			}
		}
	}

	/// The encoding `SetWhitePoint` and `SetPrimaries` make of an unadapted
	/// white point and, unless Gray, primaries that `ICCProfile` has already
	/// found storable: each snaps to a named value within 1e-3 or is stored as
	/// `Customxy`.
	init(whitePoint: (x: Double, y: Double), primaries: [(x: Double, y: Double)]?) {
		if Self.approxEq(whitePoint.x, 0.3127) && Self.approxEq(whitePoint.y, 0.3290) {
			self.whitePoint = .d65
		} else if Self.approxEq(whitePoint.x, 1 / 3) && Self.approxEq(whitePoint.y, 1 / 3) {
			self.whitePoint = .e
		} else if Self.approxEq(whitePoint.x, 0.314) && Self.approxEq(whitePoint.y, 0.351) {
			self.whitePoint = .dci
		} else {
			self.whitePoint = .custom(
				Chromaticity(
					x: Self.millionths(whitePoint.x),
					y: Self.millionths(whitePoint.y)))
		}

		guard let primaries else {
			self.primaries = nil
			return
		}
		let named: [(Primaries, [(Double, Double)])] = [
			(.sRGB, [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)]),
			(.bt2100, [(0.708, 0.292), (0.170, 0.797), (0.131, 0.046)]),
			(.p3, [(0.680, 0.320), (0.265, 0.690), (0.150, 0.060)]),
		]
		if let match = named.first(where: { _, target in
			zip(primaries, target).allSatisfy {
				Self.approxEq($0.x, $1.0) && Self.approxEq($0.y, $1.1)
			}
		}) {
			self.primaries = match.0
		} else {
			let c = primaries.map {
				Chromaticity(x: Self.millionths($0.x), y: Self.millionths($0.y))
			}
			self.primaries = .custom(red: c[0], green: c[1], blue: c[2])
		}
	}

	/// The source `skcms_Parse` makes of the profile `MaybeCreateProfile`
	/// writes for this encoding and `transfer`, or nil where it fails. A PQ or
	/// HLG candidate that `CanToneMap` accepts carries a 'cicp' tag and
	/// evaluates through skcms's PQ or HLG curve; any other PQ or HLG candidate
	/// carries a 64-entry 'curv'.
	func candidate(for transfer: TransferFunction) -> ICCSource? {
		guard let toXYZD50 = candidateColorants() else { return nil }
		if let primaries, transfer == .pq || transfer == .hlg {
			let canToneMap: Bool =
				switch (primaries, whitePoint) {
				case (.p3, .d65), (.p3, .dci): true
				case (.sRGB, .d65), (.bt2100, .d65): true
				default: false
				}
			if canToneMap {
				return .highDynamicRange(
					transfer == .pq ? .pq : .hlg, toXYZD50: toXYZD50)
			}
		}
		guard let curve = Self.candidateCurve(for: transfer) else { return nil }
		return .matrixTRC(curves: [curve, curve, curve], toXYZD50: toXYZD50)
	}

	/// `DetectTransferFunction`: the first candidate `profile` is approximately
	/// equal to, or nil for Unknown. The gamma pre-check reads the first TRC's
	/// parametric curve for every channel, as upstream's `trc->` does, and fits
	/// no table curve (no `skcms_ApproximateCurve`).
	func transferFunction(of profile: ICCParsedProfile) -> TransferFunction? {
		func matches(_ transfer: TransferFunction) -> Bool {
			candidate(for: transfer)?.isApproximatelyEqual(to: profile.source) == true
		}
		if let gamma = Self.gamma(of: profile.curves),
			let transfer = TransferFunction(gamma: Double(gamma)), matches(transfer)
		{
			return transfer
		}
		return TransferFunction.detectionOrder.first(where: matches)
	}

	/// The gamma `DetectTransferFunction` reads before trying the enum
	/// candidates: `1 / g` of the first curve's parametric fields, taken for
	/// every channel whose own curve has no table, when those fields are a pure
	/// power; nil unless the three channels agree within 1e-4. A channel with a
	/// table gives no gamma, since skcms's table curve overlays its parametric
	/// `a` with a null pointer and `ICCCurve` keeps default fields.
	private static func gamma(of curves: [ICCCurve]?) -> Float? {
		guard let curves else { return nil }
		let first = curves[0]
		guard first.a == 1, first.b == 0, first.d == 0, first.e == 0, first.f == 0
		else { return nil }
		let gamma = curves.map { $0.table.isEmpty ? 1 / first.g : 0 }
		guard gamma[0] != 0, abs(gamma[0] - gamma[1]) < 1e-4,
			abs(gamma[1] - gamma[2]) < 1e-4
		else { return nil }
		return gamma[0]
	}

	private static func approxEq(_ a: Double, _ b: Double) -> Bool {
		abs(a - b) <= 1e-3
	}

	private static func millionths(_ value: Double) -> Int32 {
		Int32(Float(value * 1_000_000).rounded(.toNearestOrAwayFromZero))
	}

	/// `WriteICCS15Fixed16` followed by `read_big_fixed` (jxl_cms_internal.h:403-415, skcms.cc).
	private static func s15Fixed16(_ value: Float) -> Float? {
		guard -32767.995 <= value, value <= 32767.995 else { return nil }
		let fixed = Int32((value * 65536).rounded(.toNearestOrAwayFromZero))
		return Float(fixed) * (1 / 65536)
	}

	private var whitePointXY: (Double, Double) {
		switch whitePoint {
		case .d65: (0.3127, 0.3290)
		case .e: (1.0 / 3, 1.0 / 3)
		case .dci: (0.314, 0.351)
		case .custom(let c):
			(Double(c.x) * (1.0 / 1_000_000), Double(c.y) * (1.0 / 1_000_000))
		}
	}

	private static func primaryXYs(for primaries: Primaries) -> [(Double, Double)] {
		switch primaries {
		case .sRGB:
			[
				(0.639998686, 0.330010138), (0.300003784, 0.600003357),
				(0.150002046, 0.059997204),
			]
		case .bt2100: [(0.708, 0.292), (0.170, 0.797), (0.131, 0.046)]
		case .p3: [(0.680, 0.320), (0.265, 0.690), (0.150, 0.060)]
		case .custom(let r, let g, let b):
			[r, g, b].map { (c: Chromaticity) -> (Double, Double) in
				(Double(c.x) * (1.0 / 1_000_000), Double(c.y) * (1.0 / 1_000_000))
			}
		}
	}

	/// Reproduces the Gray `wtpt` check or the RGB `chad` and `r/g/bXYZ` tags
	/// as `MaybeCreateProfileImpl` writes them and `skcms_Parse` reads them.
	private func candidateColorants() -> [[Float]]? {
		let wp = whitePointXY
		guard let primaries else {
			guard let wtpt = ICCProfile.whiteXYZ((wp.0, wp.1)),
				wtpt.allSatisfy({ Self.s15Fixed16($0) != nil })
			else { return nil }
			return [
				[Float(0x0000_f6d6) * (1 / 65536), 0, 0],
				[0, 1, 0],
				[0, 0, Float(0x0000_d32d) * (1 / 65536)],
			]
		}
		guard wp.1 != 0,
			let chad = Self.adaptToXYZD50(wx: Float(wp.0), wy: Float(wp.1)),
			chad.allSatisfy({ row in row.allSatisfy { Self.s15Fixed16($0) != nil } }),
			let toXYZ = Self.primariesToXYZ(Self.primaryXYs(for: primaries), white: wp)
		else { return nil }
		let adapted = Self.multiply3x3(chad, toXYZ)
		var quantized: [[Float]] = []
		quantized.reserveCapacity(3)
		for row in adapted {
			var outRow: [Float] = []
			outRow.reserveCapacity(3)
			for value in row {
				guard let q = Self.s15Fixed16(value) else { return nil }
				outRow.append(q)
			}
			quantized.append(outRow)
		}
		return quantized
	}

	private static func adaptToXYZD50(wx: Float, wy: Float) -> [[Float]]? {
		guard wx >= 0, wx <= 1, wy > 0, wy <= 1 else { return nil }
		let w: [Float] = [wx / wy, 1, (1 - wx - wy) / wy]
		guard w[0].isFinite, w[2].isFinite else { return nil }
		let lms = multiply3x3Vector(ICCProfile.bradfordMatrix, w)
		let lms50 = multiply3x3Vector(ICCProfile.bradfordMatrix, [0.96422, 1, 0.82521])
		guard lms[0] != 0, lms[1] != 0, lms[2] != 0 else { return nil }
		let diag: [[Float]] = [
			[lms50[0] / lms[0], 0, 0],
			[0, lms50[1] / lms[1], 0],
			[0, 0, lms50[2] / lms[2]],
		]
		guard diag[0][0].isFinite, diag[1][1].isFinite, diag[2][2].isFinite else {
			return nil
		}
		return multiply3x3(
			ICCProfile.bradfordInverseMatrix,
			multiply3x3(diag, ICCProfile.bradfordMatrix))
	}

	private static func primariesToXYZ(
		_ primaries: [(Double, Double)], white: (Double, Double)
	) -> [[Float]]? {
		let (wx, wy) = (Float(white.0), Float(white.1))
		guard wx >= 0, wx <= 1, wy > 0, wy <= 1 else { return nil }
		let (rx, ry) = (Float(primaries[0].0), Float(primaries[0].1))
		let (gx, gy) = (Float(primaries[1].0), Float(primaries[1].1))
		let (bx, by) = (Float(primaries[2].0), Float(primaries[2].1))
		let m: [[Float]] = [
			[rx, gx, bx],
			[ry, gy, by],
			[1 - rx - ry, 1 - gx - gy, 1 - bx - by],
		]
		guard let inv = invert3x3(m) else { return nil }
		let w: [Float] = [wx / wy, 1, (1 - wx - wy) / wy]
		guard w[0].isFinite, w[2].isFinite else { return nil }
		let xyz = multiply3x3Vector(inv, w)
		let scale: [[Float]] = [
			[xyz[0], 0, 0],
			[0, xyz[1], 0],
			[0, 0, xyz[2]],
		]
		return multiply3x3(m, scale)
	}

	private static func multiply3x3(_ a: [[Float]], _ b: [[Float]]) -> [[Float]] {
		var c = [[Float]](repeating: [0, 0, 0], count: 3)
		for x in 0..<3 {
			let col = [Double(b[0][x]), Double(b[1][x]), Double(b[2][x])]
			for y in 0..<3 {
				c[y][x] = Float(
					Double(a[y][0]) * col[0] + Double(a[y][1]) * col[1]
						+ Double(a[y][2]) * col[2])
			}
		}
		return c
	}

	private static func multiply3x3Vector(_ a: [[Float]], _ b: [Float]) -> [Float] {
		(0..<3).map { y in
			var sum = 0.0
			for x in 0..<3 { sum += Double(a[y][x]) * Double(b[x]) }
			return Float(sum)
		}
	}

	private static func invert3x3(_ m: [[Float]]) -> [[Float]]? {
		let d = m.map { $0.map(Double.init) }
		let temp = [
			[
				d[1][1] * d[2][2] - d[1][2] * d[2][1],
				d[0][2] * d[2][1] - d[0][1] * d[2][2],
				d[0][1] * d[1][2] - d[0][2] * d[1][1],
			],
			[
				d[1][2] * d[2][0] - d[1][0] * d[2][2],
				d[0][0] * d[2][2] - d[0][2] * d[2][0],
				d[0][2] * d[1][0] - d[0][0] * d[1][2],
			],
			[
				d[1][0] * d[2][1] - d[1][1] * d[2][0],
				d[0][1] * d[2][0] - d[0][0] * d[2][1],
				d[0][0] * d[1][1] - d[0][1] * d[1][0],
			],
		]
		let det = d[0][0] * temp[0][0] + d[0][1] * temp[1][0] + d[0][2] * temp[2][0]
		guard abs(det) >= 1e-10 else { return nil }
		let idet = 1 / det
		return temp.map { row in row.map { Float($0 * idet) } }
	}

	private static func candidateCurve(for transfer: TransferFunction) -> ICCCurve? {
		switch transfer {
		case .gamma(let tenMillionths):
			let raw = Float(1 / (Double(tenMillionths) * (1 / 10_000_000)))
			guard let g = s15Fixed16(raw) else { return nil }
			var curve = ICCCurve(table: [])
			curve.g = g
			return curve
		case .sRGB:
			return parametricCurve([
				2.4, Float(1 / 1.055), Float(0.055 / 1.055), Float(1 / 12.92),
				0.04045,
			])
		case .bt709:
			return parametricCurve([
				Float(1 / 0.45), Float(1 / 1.099), Float(0.099 / 1.099),
				Float(1 / 4.5), 0.081,
			])
		case .linear:
			return parametricCurve([1, 1, 0, 1, 0])
		case .dci:
			return parametricCurve([2.6, 1, 0, 1, 0])
		case .pq, .hlg:
			let table = (0..<64).map { i -> Float in
				let x = Double(Float(i) / 63)
				let y = min(
					max(transfer == .pq ? pqDisplay(x) : hlgDisplay(x), 0), 1)
				return Float(
					UInt16(Float(y * 65535).rounded(.toNearestOrAwayFromZero)))
					* (1 / 65535)
			}
			return ICCCurve(table: table)
		}
	}

	private static func parametricCurve(_ params: [Float]) -> ICCCurve? {
		var q: [Float] = []
		q.reserveCapacity(5)
		for p in params {
			guard let v = s15Fixed16(p) else { return nil }
			q.append(v)
		}
		var curve = ICCCurve(table: [])
		(curve.g, curve.a, curve.b, curve.c, curve.d) = (q[0], q[1], q[2], q[3], q[4])
		return curve
	}

	private static func pqDisplay(_ e: Double) -> Double {
		guard e > 0 else { return 0 }
		let m1 = 2610.0 / 16384
		let m2 = (2523.0 / 4096) * 128
		let c1 = 3424.0 / 4096
		let c2 = (2413.0 / 4096) * 32
		let c3 = (2392.0 / 4096) * 32
		let xp = Foundation.pow(e, 1 / m2)
		let num = max(xp - c1, 0)
		let den = c2 - c3 * xp
		return Double(Float(Foundation.pow(num / den, 1 / m1)))
	}

	private static func hlgDisplay(_ e: Double) -> Double {
		guard e > 0 else { return 0 }
		if e <= 0.5 { return Double(Float(e * e * (1 / 3))) }
		let a = 0.17883277
		let ra = 1 / a
		let b = 1 - 4 * a
		let c = 0.5599107295
		let inv12 = 1.0 / 12
		return Double(Float((Foundation.exp((e - c) * ra) + b) * inv12))
	}
}
