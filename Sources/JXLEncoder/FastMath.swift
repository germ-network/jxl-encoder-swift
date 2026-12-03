//
//  FastMath.swift
//  JXLEncoder
//
//  `log2`, `pow2` and `pow` follow libjxl's lib/jxl/base/fast_math-inl.h. These
//  are deliberately *not* libm: the quantization weights and entropy cost
//  estimates are built with these exact approximations, and substituting
//  accurate versions changes them.
//

enum FastMath {
	/// Base-2 logarithm via a 2,2 rational polynomial after range reduction.
	/// Undefined for negative or NaN input, matching the reference.
	static func log2(_ x: Float) -> Float {
		let p0: Float = -1.850_383_340_051_831_0e-06
		let p1: Float = 1.428_716_047_008_375_5
		let p2: Float = 7.424_587_332_782_056_6e-01
		let q0: Float = 9.903_281_427_759_071_9e-01
		let q1: Float = 1.009_671_857_224_114_8
		let q2: Float = 1.740_934_300_336_685_3e-01

		let xBits = Int32(bitPattern: x.bitPattern)
		// Range reduction to [-1/3, 1/3]; 0x3f2aaaab is 2/3.
		let expBits = xBits &- 0x3F2A_AAAB
		let expShifted = expBits >> 23
		let mantissa = Float(bitPattern: UInt32(bitPattern: xBits &- (expShifted << 23)))
		let expValue = Float(expShifted)

		let t = mantissa - 1.0
		var yp = p2
		var yq = q2
		yp = p1.addingProduct(yp, t)
		yq = q1.addingProduct(yq, t)
		yp = p0.addingProduct(yp, t)
		yq = q0.addingProduct(yq, t)
		return yp / yq + expValue
	}

	/// 2^x, max relative error ~3e-7.
	static func pow2(_ x: Float) -> Float {
		let floored = x.rounded(.down)
		let exponent = Float(
			bitPattern: UInt32(bitPattern: (Int32(floored) &+ 127) << 23))
		let frac = x - floored

		var num = frac + 1.017_490_63e+01
		num = Float(4.886_877_98e+01).addingProduct(num, frac)
		num = Float(9.855_065_91e+01).addingProduct(num, frac)
		num = num * exponent

		var den = Float(-2.223_288_56e-02).addingProduct(frac, 2.102_429_58e-01)
		den = Float(-1.944_149_90e+01).addingProduct(den, frac)
		den = Float(9.855_066_33e+01).addingProduct(den, frac)
		return num / den
	}

	/// `FastPowf`: `pow2(log2(base) * exponent)`, which the quantization weight
	/// interpolation uses in place of libm's `pow`.
	static func pow(_ base: Float, _ exponent: Float) -> Float {
		pow2(log2(base) * exponent)
	}
}
