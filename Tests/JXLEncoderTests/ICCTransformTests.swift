import Testing

@testable import JXLEncoder

/// The curves, lookup tables and source transform skcms evaluates for a profile
/// give the values skcms_Transform gives, bit for bit.
@Suite("ICC transform")
struct ICCTransformTests {
	@Test(
		"a curve read from a tag sequence reports its size rounded up to 4 bytes (skcms.cc:888-913)",
		.disabled("not yet implemented"))
	func readReportsPaddedSize() {}

	@Test(
		"an 8-bit table entry is scaled by 1/255 and a 16-bit entry by 1/65535 (Transform_inl.h:596-606)",
		.disabled("not yet implemented"))
	func tableEntriesScaleByWidth() {}

	@Test(
		"a table within 1/(2N) of the identity line canonicalizes to the identity curve (skcms.cc:1240-1254)",
		.disabled("not yet implemented"))
	func identityTableCanonicalized() {}

	@Test(
		"a table just outside the identity tolerance stays a table",
		.disabled("not yet implemented"))
	func nearIdentityTableKept() {}

	@Test(
		"parametric and power curves mirror negative inputs; tables clamp them (Transform_inl.h:301-319, 617-639)",
		.disabled("not yet implemented"))
	func negativeInputsMirrorOrClamp() {}

	@Test(
		"a one-entry curv of gamma 0 takes apply_tf, not apply_gamma (skcms.cc:2484-2487)",
		.disabled("not yet implemented"))
	func zeroGammaTakesTransferFunction() {}

	@Test(
		"an mft1 tag reads 8-bit input tables, grid and output tables and ignores its matrix (skcms.cc:737-862)",
		.disabled("not yet implemented"))
	func mft1Read() {}

	@Test(
		"an mft2 tag reads 16-bit tables of 2 to 4096 entries (skcms.cc:865-886)",
		.disabled("not yet implemented"))
	func mft2Read() {}

	@Test(
		"an mAB tag reads A curves, CLUT, M curves, matrix and B curves, scaling the matrix only for an XYZ PCS (skcms.cc:936-1059)",
		.disabled("not yet implemented"))
	func mABRead() {}

	@Test(
		"an mAB tag without a CLUT needs three inputs and skips the A stage (skcms.cc:1049-1055)",
		.disabled("not yet implemented"))
	func mABWithoutCLUTSkipsAStage() {}

	@Test(
		"every size, offset, channel-count, grid and width check of the A2B readers fails the read",
		.disabled("not yet implemented"))
	func malformedA2BTagsFail() {}

	@Test(
		"the B2A readers accept mft1, mft2 and mBA tags with skcms's checks (skcms.cc:1063-1183)",
		.disabled("not yet implemented"))
	func b2aTagsValidated() {}

	@Test(
		"the CLUT varies its last input fastest and weights corners in skcms's order (Transform_inl.h:685-770)",
		.disabled("not yet implemented"))
	func clutInterpolatesInSkcmsOrder() {}

	@Test(
		"one- and two-input CLUTs, as Unknown data spaces carry, interpolate like skcms",
		.disabled("not yet implemented"))
	func fewerInputCLUTsInterpolate() {}

	@Test(
		"a Lab connection space converts the table output to XYZ (Transform_inl.h:1143-1162)",
		.disabled("not yet implemented"))
	func labConnectionSpaceConvertedToXYZ() {}

	@Test(
		"a CMYK source samples inverted inputs with K = 0; another four-input source samples K = 1 (skcms.cc:2819-2828)",
		.disabled("not yet implemented"))
	func fourthChannelFollowsDataSpace() {}

	@Test(
		"unit and interior inputs through every committed LUT profile match skcms_Transform without FP contraction, bit for bit",
		.disabled("not yet implemented"))
	func matchesSkcmsGoldens() {}
}
