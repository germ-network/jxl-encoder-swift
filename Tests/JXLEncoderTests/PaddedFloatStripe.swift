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
	let paddedWidth = Geometry.roundUp(rect.width, to: Geometry.blockDim)
	let paddedHeight = Geometry.roundUp(rect.height, to: Geometry.blockDim)
	var planes = [[Float]](
		repeating: [Float](repeating: 0, count: paddedWidth * paddedHeight),
		count: channels)
	for c in 0..<channels {
		for y in 0..<rect.height {
			let sourceRow = (rect.y0 + y) * sourceWidth + rect.x0
			for x in 0..<rect.width {
				planes[c][y * paddedWidth + x] =
					source[(sourceRow + x) * channels + c]
			}
		}
		PlaneBuffer.replicateEdges(
			&planes[c], width: rect.width, height: rect.height,
			paddedWidth: paddedWidth, paddedHeight: paddedHeight)
	}
	return PaddedStripe(width: paddedWidth, height: paddedHeight, planes: planes)
}
