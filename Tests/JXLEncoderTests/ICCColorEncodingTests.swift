import Testing

@testable import JXLEncoder

/// The candidate profiles libjxl writes for a colour encoding, and the
/// transfer function it detects by comparing a profile with them.
@Suite("ICC colour encoding")
struct ICCColorEncodingTests {
	@Test(
		"SetGamma rejects gammas outside [1/8192, 1], maps values within 1e-3 of 1 and 1/2.6 to Linear and DCI, and stores roundf(g·1e7) otherwise",
		.disabled("not yet implemented"))
	func setGamma() {}

	@Test(
		"white points and primaries within 1e-3 of a named value snap to it; others are stored in millionths",
		.disabled("not yet implemented"))
	func whitePointAndPrimariesSnap() {}

	@Test(
		"sRGB primaries write the values GetPrimaries returns, not the snap literals (color_encoding_cms.h:352-397)",
		.disabled("not yet implemented"))
	func sRGBPrimariesUseCanonicalValues() {}

	@Test(
		"SDR and gamma candidates carry the para curves and D50-adapted colorants MaybeCreateProfile writes",
		.disabled("not yet implemented"))
	func sdrCandidatesCarryParametricTRCs() {}

	@Test(
		"PQ and HLG candidates for named primaries at D65, and P3 at DCI, evaluate through skcms's cicp curve; 2100 or sRGB at DCI do not (jxl_cms_internal.h:249-260)",
		.disabled("not yet implemented"))
	func toneMappableHDRCandidateUsesCICP() {}

	@Test(
		"any other PQ or HLG candidate is a 64-entry curv without tone mapping (jxl_cms_internal.h:197-233)",
		.disabled("not yet implemented"))
	func otherHDRCandidateIsSixtyFourEntryTable() {}

	@Test(
		"a Gray candidate repeats its kTRC through the diagonal of the fixed D50 header illuminant",
		.disabled("not yet implemented"))
	func grayCandidateUsesFixedIlluminant() {}

	@Test(
		"every candidate equals the source parsed from pinned libjxl's candidate bytes for the same encoding",
		.disabled("not yet implemented"))
	func candidatesMatchPinnedLibjxl() {}

	@Test(
		"detection returns the first match: the gamma pre-check, then 709, Linear, sRGB, PQ, DCI, HLG",
		.disabled("not yet implemented"))
	func firstMatchingCandidateWins() {}

	@Test(
		"the gamma pre-check reads the first TRC's parametric curve for every channel and fits no table curve (jxl_cms.cc:545-566)",
		.disabled("not yet implemented"))
	func gammaPreCheckReadsFirstTRC() {}

	@Test(
		"no candidate where MaybeCreateProfile fails: white x outside [0, 1] or y outside (0, 1], a Gray wtpt beyond s15, singular primaries",
		.disabled("not yet implemented"))
	func candidateIsNilWhereMaybeCreateProfileFails() {}
}
