//
//  PlaneBuffer.swift
//  JXLEncoder
//
//  Interleaved-to-planar extraction with the edge replication the reference
//  applies in `PadImageToBlockMultipleInPlace` (lib/jxl/image_ops.cc).
//
//  Padding matters for correctness, not just tidiness: the encoder transforms
//  whole 8x8 blocks, so any image whose dimensions are not a multiple of 8 has
//  its final row and column of blocks fed partly from replicated edge pixels.
//

/// Three planar float channels covering one rectangle of an image, padded out
/// to whole blocks.
public struct PaddedStripe: Sendable {
	public let width: Int
	public let height: Int
	public var planes: [[Float]]

	public init(width: Int, height: Int, planes: [[Float]]) {
		self.width = width
		self.height = height
		self.planes = planes
	}

	public func plane(_ channel: Int) -> [Float] { planes[channel] }

	/// Every channel at the same resolution, which is what the pixel path
	/// always produces.
	public var channelPlanes: ChannelPlanes {
		ChannelPlanes(
			planes: planes,
			widths: [width, width, width],
			heights: [height, height, height])
	}
}

/// Three planes that may differ in resolution.
///
/// Chroma subsampling is the only thing that makes them differ, and it only
/// arises from JPEG recompression — the pixel path is always 4:4:4.
public struct ChannelPlanes: Sendable {
	public let planes: [[Float]]
	public let widths: [Int]
	public let heights: [Int]

	public init(planes: [[Float]], widths: [Int], heights: [Int]) {
		self.planes = planes
		self.widths = widths
		self.heights = heights
	}
}

public enum PlaneBuffer {
	/// Copies `rect` out of an interleaved 8-bit sRGB source, linearizing on the
	/// way in, and pads it up to whole blocks by repeating the last real column,
	/// then the last real row. The whole-image linear plane never has to be
	/// materialised — the encoder holds only one stripe's worth of floats at a
	/// time.
	///
	/// Byte-identical to linearizing the whole image first and then padding:
	/// linearization is a pure per-sample lookup, and padding replicates values
	/// that are already linearized, so the order does not matter. `channels` is
	/// the source read-stride only (input may be RGB or RGBA); exactly three
	/// planes are always produced, matching the pixel path.
	public static func copyAndPadLinearizing(
		source: [UInt8],
		sourceWidth: Int,
		channels: Int = 3,
		rect: Rect
	) -> PaddedStripe {
		let paddedWidth = Geometry.roundUp(rect.width, to: Geometry.blockDim)
		let paddedHeight = Geometry.roundUp(rect.height, to: Geometry.blockDim)

		var planes = [[Float]](
			repeating: [Float](repeating: 0, count: paddedWidth * paddedHeight),
			count: 3)

		for c in 0..<3 {
			for y in 0..<rect.height {
				let sourceRow = (rect.y0 + y) * sourceWidth + rect.x0
				let destRow = y * paddedWidth
				for x in 0..<rect.width {
					planes[c][destRow + x] =
						SRGBTransfer.linearize(
							source[(sourceRow + x) * channels + c])
				}
			}
			replicateEdges(
				&planes[c], width: rect.width, height: rect.height,
				paddedWidth: paddedWidth, paddedHeight: paddedHeight)
		}

		return PaddedStripe(width: paddedWidth, height: paddedHeight, planes: planes)
	}

	/// Pads a plane whose top-left `width`×`height` samples are filled, in
	/// place. Each real row's tail repeats its last sample, then the last real
	/// row is copied down over the remaining rows, so the bottom-right corner
	/// comes from the last real pixel (libjxl image_ops.cc
	/// PadImageToBlockMultipleInPlace).
	static func replicateEdges(
		_ plane: inout [Float],
		width: Int,
		height: Int,
		paddedWidth: Int,
		paddedHeight: Int
	) {
		for y in 0..<height {
			let row = y * paddedWidth
			let last = plane[row + width - 1]
			for x in width..<paddedWidth {
				plane[row + x] = last
			}
		}
		let lastRow = (height - 1) * paddedWidth
		for y in height..<paddedHeight {
			let row = y * paddedWidth
			for x in 0..<paddedWidth {
				plane[row + x] = plane[lastRow + x]
			}
		}
	}
}
