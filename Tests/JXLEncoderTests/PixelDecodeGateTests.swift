#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation
	import Testing

	@testable import JXLEncoder

	/// djxl decodes Swift pixel codestreams. The binary comes only from
	/// DJXL_REFERENCE; with it set, a missing binary or failed decode fails.
	@Suite("Pixel decode gates")
	struct PixelDecodeGateTests {
		static var decoder: String? { ExternalDecoder.binary(variable: "DJXL_REFERENCE") }

		// Moved unchanged from StreamingNativeIntegrationTests.
		@Test(
			.enabled(if: decoder != nil),
			arguments: [(2048, 256), (2304, 256), (2057, 257)])
		func streamingOutputDecodesWithDjxl(size: (Int, Int)) throws {
		}

		// Moved unchanged from FiniteDistanceNativeIntegrationTests.
		@Test(.enabled(if: decoder != nil))
		func extremeFiniteCodestreamsDecodeWithFiniteSamples() async throws {
		}

		// Moved unchanged from PixelResamplingNativeIntegrationTests.
		@Test(.enabled(if: decoder != nil))
		func decodedOddRGBAndGrayKeepOutputDimensionsAndMeaning() async throws {
		}

		// Moved unchanged from ModularDCNativeIntegrationTests.
		@Test(
			"encoded multi-group pixels decode with meaningful reconstruction and clean seams",
			.enabled(if: decoder != nil))
		func encodedPixelDCDecodesAcrossGroups() throws {
		}

		// Moved unchanged from CoeffOrderNativeIntegrationTests.
		@Test(
			"default-order pixel codestream decodes natively",
			.enabled(if: decoder != nil))
		func defaultOrderPixelCodestreamDecodes() throws {
		}

		struct PlacementCase: Sendable, CustomTestStringConvertible {
			var width: Int
			var height: Int
			var distance: Float
			var expectsStreaming: Bool
			var testDescription: String {
				"\(width)x\(height) d\(distance) \(expectsStreaming ? "streaming" : "one-shot")"
			}
		}

		static let placementCases: [PlacementCase] =
			[1, 3].flatMap { distance in
				[
					PlacementCase(
						width: 1, height: 1, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 7, height: 9, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 255, height: 257, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 257, height: 255, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 2048, height: 256, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 2304, height: 256, distance: distance,
						expectsStreaming: true),
					PlacementCase(
						width: 768, height: 768, distance: distance,
						expectsStreaming: true),
					PlacementCase(
						width: 2057, height: 257, distance: distance,
						expectsStreaming: true),
				]
			}

		/// Every 256-px group carries its own high-frequency texture, so a group
		/// decoded with another group's AC shows up as one group's error far above
		/// the rest. With at least three full groups, each full group's MAE must stay
		/// under 2x the lower median full-group MAE + 4 on 0-255: the constants of
		/// the ModularDC seam bound, with the median group in place of the overall
		/// MAE. Smaller frames check dimensions and finiteness only.
		@Test(.enabled(if: decoder != nil), arguments: placementCases)
		func groupPlacement(_ placement: PlacementCase) throws {
		}

		/// A base shared by every group (a function of x % 256, y % 256) plus a
		/// zero-mean 2-4 px texture seeded by the group index, so groups differ
		/// in AC but not in error statistics.
		static func makePlacementImage(width: Int, height: Int) throws -> ImageBuffer {
			fatalError("contract: implemented in build")
		}
	}
#endif
