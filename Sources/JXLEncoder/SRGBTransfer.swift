//
//  SRGBTransfer.swift
//  JXLEncoder
//
//  The encoder core works in linear light, so 8-bit sRGB input must be
//  linearized before the XYB transform. Feeding sRGB-encoded values straight in
//  double-applies gamma and wrecks quality, so this step is not optional.
//
//  The table caches `TF_SRGB::DisplayFromEncoded` (libjxl
//  lib/jxl/cms/transfer_functions-inl.h) over the 256 byte values, scaled as
//  the public encoder scales 8-bit input.
//

enum SRGBTransfer {
	static func linearize(_ value: UInt8) -> Float {
		lut[Int(value)]
	}

	/// The public encoder's 8-bit input scaling: a multiply by the float
	/// reciprocal, which differs from dividing by 255 on about half the bytes.
	static let byteScale: Float = 1.0 / 255

	/// `TF_SRGB::DisplayFromEncoded`: the linear segment at or below the
	/// sRGB threshold, the rational polynomial above it, with the input's sign
	/// carried through.
	static func displayFromEncoded(_ encoded: Float) -> Float {
		let signBit = encoded.bitPattern & 0x8000_0000
		let x = Float(bitPattern: encoded.bitPattern & 0x7FFF_FFFF)
		let linear = x * lowDivInv
		let magnitude = x > thresholdSRGBToLinear ? evalRationalPolynomial(x) : linear
		return Float(bitPattern: (magnitude.bitPattern & 0x7FFF_FFFF) | signBit)
	}

	private static let thresholdSRGBToLinear: Float = 0.04045
	private static let lowDivInv: Float = 1.0 / 12.92

	private static let p: [Float] = [
		2.200248328e-04, 1.043637593e-02, 1.624820318e-01,
		7.961564959e-01, 8.210152774e-01,
	]
	private static let q: [Float] = [
		2.631846970e-01, 1.076976492e+00, 4.987528350e-01,
		-5.512498495e-02, 6.521209011e-03,
	]

	/// `EvalRationalPolynomial`: both polynomials by Horner's scheme with fused
	/// multiply-adds, then one division.
	private static func evalRationalPolynomial(_ x: Float) -> Float {
		var yp = p[4]
		var yq = q[4]
		for degree in stride(from: 3, through: 0, by: -1) {
			yp = p[degree].addingProduct(yp, x)
			yq = q[degree].addingProduct(yq, x)
		}
		return yp / yq
	}

	static let lut: [Float] = (0...255).map {
		displayFromEncoded(Float($0) * byteScale)
	}
}
