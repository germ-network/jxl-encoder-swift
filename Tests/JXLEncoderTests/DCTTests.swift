import Testing

@testable import JXLEncoder

/// Differential tests against the pinned full-libjxl DCT8, fed the
/// XYB stage output so the two stages compose exactly as they do in the encoder.
@Suite("DCT")
struct DCTTests {
	@Test("matches full-libjxl bit-for-bit on the edge-case fixture")
	func matchesReference() throws {
		let xyb = try StageDump(fixture: "edge_xyb")
		let expected = try StageDump(fixture: "edge_dct")

		// The reference stores each block's 64 coefficients consecutively, in
		// block-raster order.
		let blocksX = xyb.width / DCT.blockDim
		let blocksY = xyb.height / DCT.blockDim
		var worstULP = 0
		for channel in 0..<3 {
			#expect(expected.planes[channel].count == blocksX * blocksY * DCT.blockSize)
			for by in 0..<blocksY {
				for bx in 0..<blocksX {
					let actual = DCT.forward8x8(
						pixels: xyb.planes[channel], stride: xyb.width,
						originX: bx * DCT.blockDim,
						originY: by * DCT.blockDim)
					let base = (by * blocksX + bx) * DCT.blockSize
					for i in 0..<DCT.blockSize {
						worstULP = max(
							worstULP,
							ulpDistance(
								actual[i],
								expected.planes[channel][base + i]))
					}
				}
			}
		}
		#expect(worstULP == 0)
	}

	/// A flat block has all its energy in DC. The reference folds 1/N into each
	/// of the two passes, so DC ends up at the block mean rather than 64x it —
	/// this pins that scaling, which is easy to drop silently.
	@Test("flat block puts all energy in DC at the mean value")
	func flatBlockIsDCOnly() {
		let level: Float = 0.75
		let plane = [Float](repeating: level, count: 64)
		let coeffs = DCT.forward8x8(pixels: plane, stride: 8, originX: 0, originY: 0)

		#expect(coeffs[0] == level)
		for i in 1..<64 {
			#expect(abs(coeffs[i]) < 1e-6)
		}
	}

	/// The transform is its own inverse-transpose pair, so a block that is
	/// symmetric about the diagonal must produce symmetric coefficients. Catches
	/// a transposed or mis-strided pass that a flat block would not.
	@Test("symmetric input yields symmetric coefficients")
	func symmetry() {
		var plane = [Float](repeating: 0, count: 64)
		for y in 0..<8 {
			for x in 0..<8 { plane[y * 8 + x] = Float(x * y) / 49 }
		}
		let coeffs = DCT.forward8x8(pixels: plane, stride: 8, originX: 0, originY: 0)
		for y in 0..<8 {
			for x in 0..<8 {
				#expect(abs(coeffs[y * 8 + x] - coeffs[x * 8 + y]) < 1e-6)
			}
		}
	}
}
