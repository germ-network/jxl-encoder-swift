import Testing

@testable import JXLEncoder

/// Internal geometry that disagrees is a programmer error: like libjxl's
/// JXL_ENSURE and U32 selector failure, the encoder stops rather than skip
/// samples or TOC entries.
@Suite("Encoder internal guards")
struct EncoderGuardTests {
	@Test("TOC entries cover every band edge")
	func tocEntryCoversEveryBandEdge() throws {
		let largest = 4_211_712 + (1 << 30) - 1
		let expected: [(size: Int, selector: Int, bits: Int, value: Int)] = [
			(0, 0, 10, 0), (1023, 0, 10, 1023),
			(1024, 1, 14, 0), (17407, 1, 14, 16383),
			(17408, 2, 22, 0), (4_211_711, 2, 22, 4_194_303),
			(4_211_712, 3, 30, 0), (largest, 3, 30, (1 << 30) - 1),
		]
		for row in expected {
			let entry = FrameAssembly.tocEntry(size: row.size)
			#expect(
				entry == (row.selector, row.bits, row.value),
				"size \(row.size)")
		}
	}

	#if compiler(>=6.2) && (os(macOS) || os(Linux))
		@Test("a section beyond the largest TOC band traps")
		func tocEntryTrapsBeyondLargestBand() async {
			await #expect(processExitsWith: .failure) {
				_ = FrameAssembly.tocEntry(size: 4_211_712 + (1 << 30))
			}
		}

		@Test("an oversized XYB stripe traps")
		func computeACGroupTrapsOnOversizedStripe() async {
			await #expect(processExitsWith: .failure) {
				// Twice the group's width: each row wraps onto the next rather
				// than leaving the array.
				let wide = PaddedStripe(
					width: 16, height: 4,
					planes: [[Float]](
						repeating: [Float](repeating: 0, count: 16 * 4),
						count: 3))
				_ = Encoder.computeACGroup(
					xybAt: { _ in wide }, dim: ImageDim(width: 8, height: 8),
					groupX: 0, groupY: 0,
					params: try DistanceParams(distance: 1))
			}
		}

		@Test("an AC group overrunning its DC group traps")
		func assembleTrapsOnOutOfRangeGroup() async {
			await #expect(processExitsWith: .failure) {
				let dim = ImageDim(width: 16, height: 16)
				// Three blocks across a two-block DC group: the third wraps onto
				// the next row rather than leaving the array.
				let output = Encoder.ACGroupOutput(
					groupX: 0, groupY: 0, widthInBlocks: 3, heightInBlocks: 1,
					section: SectionWriter(),
					rawDC: [[Float]](
						repeating: [Float](repeating: 0, count: 3), count: 3
					),
					quantField: [UInt8](repeating: 1, count: 3))
				var sections = [SectionWriter](
					repeating: SectionWriter(),
					count: 2 + dim.dcGroupCount + dim.groupCount)
				_ = try Encoder.assemble(
					outputs: [output], dim: dim,
					params: try DistanceParams(distance: 1), sections: &sections
				)
			}
		}

		@Test("a JPEG group DC copy overrunning its DC group traps")
		func copyGroupDCTrapsOnOverrun() async {
			await #expect(processExitsWith: .failure) {
				var destination = [Int32](repeating: 0, count: 2 * 2)
				// Three blocks across a two-block plane: the third wraps onto the
				// next row rather than leaving the array.
				Encoder.copyGroupDC(
					[Int32](repeating: 1, count: 3), width: 3, height: 1,
					into: &destination, destWidth: 2, destHeight: 2, x0: 0,
					y0: 0)
			}
		}
	#endif
}
