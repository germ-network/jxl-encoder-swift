import Testing

@testable import JXLEncoder

@Suite("DC group")
struct DCGroupTests {
	@Test("clamped gradient stays between its neighbours")
	func gradientClamps() {
		// straightforward interpolation when top-left sits between
		#expect(DCPredictor.clampedGradient(top: 10, left: 20, topLeft: 15) == 15)
		// clamped up when top-left is below both
		#expect(DCPredictor.clampedGradient(top: 10, left: 20, topLeft: 0) == 20)
		// clamped down when top-left is above both
		#expect(DCPredictor.clampedGradient(top: 10, left: 20, topLeft: 100) == 10)
	}
}
