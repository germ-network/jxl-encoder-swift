import Testing

@testable import JXLEncoder

/// The 8-bit sRGB linearization is upstream's transfer function applied to the
/// public encoder's input scaling; the table only caches it.
@Suite("sRGB transfer")
struct SRGBTransferTests {
	@Test(
		"every byte's table entry matches upstream's TF_SRGB of the byte times 1/255 bit for bit",
		.disabled("not yet implemented"))
	func tableMatchesTransferOnEveryByte() {}

	@Test(
		"inputs at or below the sRGB threshold take the linear segment, inputs above it the polynomial",
		.disabled("not yet implemented"))
	func thresholdSelectsSegment() {}

	@Test(
		"negative inputs map to the negated transfer of their magnitude",
		.disabled("not yet implemented"))
	func signIsCarriedThrough() {}
}
