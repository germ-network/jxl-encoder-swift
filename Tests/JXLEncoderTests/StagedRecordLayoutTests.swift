import Testing

@testable import JXLEncoder

/// Staged section entries are plain `Token` values, whose 8-byte stride is
/// load-bearing for encode memory: a frame stages millions of them. Pinning the
/// element type and stride here catches accidental widening before it shows up
/// as an unexplained memory bump.
@Suite("Staged record layout")
struct StagedRecordLayoutTests {
	@Test("staged tokens stay 8 bytes")
	func stride() {
		let writer = SectionWriter(mode: .staging(.staticAC))
		let _: [Token] = writer.staged
		#expect(MemoryLayout<Token>.stride == 8)
	}
}
