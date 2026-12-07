import Testing

@testable import JXLEncoder

/// A runner that returns without running its iterations must fail the encode,
/// as libjxl's callers fail on a runner's error status, rather than yield a
/// short frame.
@Suite("Parallel work failure")
struct ParallelWorkFailureTests {
	@Test("drain throws when the runner runs nothing", .disabled("pending"))
	func drainThrowsWhenRunnerRunsNothing() throws {}

	@Test("encode throws when the runner runs nothing", .disabled("pending"))
	func encodeThrowsWhenRunnerRunsNothing() throws {}
}
