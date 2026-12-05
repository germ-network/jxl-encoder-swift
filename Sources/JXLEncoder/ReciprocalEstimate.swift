//
//  ReciprocalEstimate.swift
//  JXLEncoder
//
//  libjxl's `AdjustQuantBias` calls Highway's `ApproximateReciprocal`, whose
//  lowering depends on the build target: FRECPE on NEON/SVE, rcp14 on AVX3*,
//  rcp_ps on AVX2/SSE, exact division on EMU128/SCALAR. The estimates differ by
//  ~1e-3 relative and feed the dequantized Y used to decorrelate B, so the
//  reference's own output is target dependent; arm64 is the reference.
//
//  This models arm64 FRECPE (FPRecipEstimate / RecipEstimate) with FPCR.FZ=1
//  and DN=1, in portable Swift so the result is the same on every architecture.
//  FZ=0 differs for subnormal inputs at or above 2^-128 and |x| >= 2^126; DN=0
//  keeps a NaN's sign and payload. None is reachable from the int32 quant input
//  AdjustQuantBias passes for |q| in 2...2^31.

enum ReciprocalEstimate {
	/// Arm's `RecipEstimate`: reciprocal of a 9-bit fixed-point value.
	static func recipEstimate(_ a: Int) -> Int {
		let rounded = a * 2 + 1
		let b = (1 << 19) / rounded
		return (b + 1) / 2
	}

	/// Reproduces `vrecpeq_f32` for one lane.
	static func apply(_ value: Float) -> Float {
		let bits = value.bitPattern
		let sign = bits & 0x8000_0000
		let exponent = Int((bits >> 23) & 0xFF)
		let fraction = bits & 0x007F_FFFF

		// Infinity and NaN
		if exponent == 0xFF {
			return fraction == 0 ? Float(bitPattern: sign) : Float.nan
		}
		// Zero returns an infinity of the same sign.
		if exponent == 0 && fraction == 0 {
			return Float(bitPattern: sign | 0x7F80_0000)
		}
		// Values whose reciprocal overflows return infinity; those whose input is
		// large enough that the reciprocal underflows return a signed zero.
		if exponent == 0 {
			// Subnormal input: the reciprocal overflows the float range.
			return Float(bitPattern: sign | 0x7F80_0000)
		}
		if exponent >= 253 {
			return Float(bitPattern: sign)
		}

		let scaled = Int(0x100 | (fraction >> 15))
		let resultExponent = 253 - exponent
		let estimate = recipEstimate(scaled)
		let resultFraction = UInt32(estimate & 0xFF) << 15
		return Float(bitPattern: sign | (UInt32(resultExponent) << 23) | resultFraction)
	}
}
