import Foundation
import Testing

/// Every full-libjxl fixture records the input, invocation and SIMD target it
/// was generated with.
@Suite("Provenance freeze")
struct ProvenanceFreezeTests {
	@Test(
		"full-libjxl fixture rows record their input, invocation and SIMD target",
		.enabled(if: PackageCheckout.isAvailable))
	func fullLibjxlRowsAreReproducible() throws {
		let manifest = try ProvenanceManifest(
			contentsOf: RepositoryLayout.provenanceManifest)
		for row in manifest.rows where row.kind == .fixture && row.origin == .fullLibjxl {
			#expect(
				row.invocation != "unrecorded" && row.invocation != "-",
				"\(row.path): invocation")
			#expect(row.input != "unrecorded" && row.input != "-", "\(row.path): input")
			#expect(row.config.contains("hwy="), "\(row.path): SIMD target")
		}
	}
}
