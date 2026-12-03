@testable import JXLEncoder

/// Test-only float entry to the production padding: copies `rect` out of an
/// interleaved float source and pads it with `PlaneBuffer.replicateEdges`.
/// Serves the full-libjxl linear fixtures, whose input is already linear.
func paddedFloatStripe(
	source: [Float],
	sourceWidth: Int,
	channels: Int = 3,
	rect: Rect
) -> PaddedStripe {
	fatalError("contract: implemented in S2")
}
