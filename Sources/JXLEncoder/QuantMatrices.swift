//
//  QuantMatrices.swift
//  JXLEncoder
//
//  The DCT8 quantization weights, computed as libjxl's `GetQuantWeights` does
//  (lib/jxl/quant_weights.cc) from the default DCT distance bands. Only the
//  8x8 transform is carried over: the port is 8x8-only.
//

enum QuantMatrices {
	static let blockSize = 64

	/// Per-channel dequantization weights, 64 per channel in block order:
	/// upstream's `table`, the reciprocal of each quantization weight.
	static let weights: [Float] = dct8QuantWeights().map { 1.0 / $0 }

	/// Quantization weights used when quantizing: upstream's `inv_table`. The
	/// first entry of each channel is zeroed: DC is carried by the separate DC
	/// image, so multiplying coefficient 0 by zero keeps it out of the AC stream.
	static let inverseWeights: [Float] = {
		var inv = dct8QuantWeights()
		for channel in 0..<3 {
			inv[channel * blockSize] = 0
		}
		return inv
	}()

	/// Upstream's default DCT distance bands (`DequantMatricesLibraryDef::DCT`).
	private static let distanceBands: [[Float]] = [
		[3150.0, 0.0, -0.4, -0.4, -0.4, -2.0],
		[560.0, 0.0, -0.3, -0.3, -0.3, -0.3],
		[512.0, -2.0, -1.0, 0.0, -1.0, -2.0],
	]

	private static let sqrt2: Float = 1.414_213_562_37

	/// `Mult`.
	private static func mult(_ v: Float) -> Float {
		if v > 0 { return 1.0 + v }
		return 1.0 / (1.0 - v)
	}

	/// `Interpolate`'s vector form: truncate to an index, then geometrically
	/// interpolate between neighbouring bands.
	private static func interpolate(_ scaledPosition: Float, _ array: [Float]) -> Float {
		let index = Int(Int32(scaledPosition))
		let frac = scaledPosition - Float(index)
		let a = array[index]
		let b = array[index + 1]
		return a * FastMath.pow(b / a, frac)
	}

	/// `GetQuantWeights` for an 8x8 transform with the default DCT distance
	/// bands: the quantization weights upstream stores as its inverse table,
	/// 64 per channel in block order, before the lowest frequency is zeroed.
	static func dct8QuantWeights() -> [Float] {
		let rows = 8
		let cols = 8
		let numBands = 6
		var out = [Float](repeating: 0, count: 3 * rows * cols)
		for c in 0..<3 {
			var bands = [distanceBands[c][0]]
			for i in 1..<numBands {
				bands.append(bands[i - 1] * mult(distanceBands[c][i]))
			}
			let scale = Float(numBands - 1) / (sqrt2 + 1e-6)
			let rcpcol = scale / Float(cols - 1)
			let rcprow = scale / Float(rows - 1)
			for y in 0..<rows {
				let dy = Float(y) * rcprow
				let dy2 = dy * dy
				for x in 0..<cols {
					let dx = Float(x) * rcpcol
					let scaledDistance = dy2.addingProduct(dx, dx).squareRoot()
					out[c * cols * rows + y * cols + x] = interpolate(
						scaledDistance, bands)
				}
			}
		}
		return out
	}

	static func inverseMatrix(channel: Int) -> ArraySlice<Float> {
		inverseWeights[channel * blockSize..<(channel + 1) * blockSize]
	}

	static func matrix(channel: Int) -> ArraySlice<Float> {
		weights[channel * blockSize..<(channel + 1) * blockSize]
	}
}
