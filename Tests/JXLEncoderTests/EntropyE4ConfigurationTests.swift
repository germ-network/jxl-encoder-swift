import Testing

@testable import JXLEncoder

/// The entropy-coding choices libjxl a7a9c787 makes at `-e 4` (kCheetah) for
/// both the pixel path and `-j 1`, pinned against the source lines that make
/// them.
@Suite("Entropy coding follows libjxl e4 configuration")
struct EntropyE4ConfigurationTests {
	@Test(
		"a one-shot frame's ANS-coded AC code signals log_alpha_size 7 (enc_ans.cc:725)",
		.disabled("pending implementation"))
	func oneShotACCodeUsesLogAlphaSeven() throws {}

	@Test(
		"a streaming frame's ANS-coded AC code signals log_alpha_size 8 (enc_ans.cc:719-721)",
		.disabled("pending implementation"))
	func streamingACCodeUsesLogAlphaEight() throws {}

	@Test(
		"Shannon cost adds symbol i into lane i mod 4 and reduces (l0+l1)+(l2+l3), as HistogramEntropy does on NEON (enc_cluster.cc:64-81)",
		.disabled("pending implementation"))
	func bitCostAccumulatesInFourLanes() throws {}

	@Test(
		"histogram distance is the four-lane combined cost minus both four-lane costs (enc_cluster.cc:84-103)",
		.disabled("pending implementation"))
	func distanceUsesFourLaneCosts() throws {}

	@Test(
		"uint-config cost adds CeilLog2(split+1) + CeilLog2(split-msb+1) for the config's signaling (enc_ans.cc:863-864)",
		.disabled("pending implementation"))
	func uintConfigCostAddsSignalingWidths() throws {}

	@Test(
		"uint-config cost adds the token extra bits exactly (enc_ans.cc:861)",
		.disabled("pending implementation"))
	func uintConfigCostAddsExtraBitsExactly() throws {}

	@Test(
		"uint-config cost carries no log_alpha_size split-field term",
		.disabled("pending implementation"))
	func uintConfigCostOmitsSplitField() throws {}
}
