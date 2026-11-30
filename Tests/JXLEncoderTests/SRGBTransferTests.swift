import Testing

@testable import JXLEncoder

/// The 8-bit sRGB linearization is upstream's transfer function applied to the
/// public encoder's input scaling; the table only caches it.
@Suite("sRGB transfer")
struct SRGBTransferTests {
	@Test(
		"every byte's table entry matches upstream's TF_SRGB of the byte times 1/255 bit for bit"
	)
	func tableMatchesTransferOnEveryByte() throws {
		let comparison = SemanticPrimitiveCase.srgbTransfer
		let reference = try SemanticDump(fixture: comparison.fixture)
		#expect(reference.fields["srgb_transfer.neon_target"] == .integers([1]))
		#expect(comparison.knownIssues.isEmpty)
		let expected = reference.restricted(to: [comparison.category])
		let scale = 1 / Float(255)
		let actual = (0...255).map { Int64(SRGBTransfer.linearize(UInt8($0)).bitPattern) }
		var emitted = SemanticDump()
		emitted.record("srgb_transfer.neon_target", .integers([1]))
		emitted.record("srgb_transfer.u8", .integers(actual))
		#expect(expected.fields.count == 2)
		#expect(emitted.differences(from: expected).isEmpty)
		let recomputed = (0...255).map {
			Int64(SRGBTransfer.displayFromEncoded(Float($0) * scale).bitPattern)
		}
		#expect(expected.fields["srgb_transfer.u8"] == .integers(recomputed))
	}

	@Test(
		"inputs at or below the sRGB threshold take the linear segment, inputs above it the polynomial"
	)
	func thresholdSelectsSegment() {
		let threshold: Float = 0.04045
		let linearSlope: Float = 1.0 / 12.92
		#expect(SRGBTransfer.displayFromEncoded(threshold) == threshold * linearSlope)
		let above = threshold.nextUp
		#expect(SRGBTransfer.displayFromEncoded(above) != above * linearSlope)
		// Bytes 10 and 11 straddle the threshold at 10/255 and 11/255.
		let scale = 1 / Float(255)
		#expect(Float(10) * scale <= threshold)
		#expect(SRGBTransfer.linearize(10) == Float(10) * scale * linearSlope)
		#expect(Float(11) * scale > threshold)
		#expect(SRGBTransfer.linearize(11) != Float(11) * scale * linearSlope)
	}

	@Test("negative inputs map to the negated transfer of their magnitude")
	func signIsCarriedThrough() {
		for value: Float in [0.01, 0.04045, 0.5, 1] {
			let positive = SRGBTransfer.displayFromEncoded(value)
			#expect(
				SRGBTransfer.displayFromEncoded(-value).bitPattern
					== (-positive).bitPattern)
		}
	}
}
