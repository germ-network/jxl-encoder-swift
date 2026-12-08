import Testing

@testable import JXLEncoder

/// A runner that returns with work left undone must fail the encode rather
/// than yield a short frame.
@Suite("Parallel work failure")
struct ParallelWorkFailureTests {
	@available(iOS 18, macOS 15, *)
	private struct IdleRunner: ParallelRunner {
		let maximumWorkers = 2
		func run(iterations: Int, _ operation: @Sendable (Int) -> Void) {}
	}

	@Test("drain throws when the runner runs nothing")
	@available(iOS 18, macOS 15, *)
	func drainThrowsWhenRunnerRunsNothing() {
		#expect(throws: EncoderError.incompleteParallelRun) {
			_ = try ParallelWork.drain(
				[1, 2, 3], maximumWorkers: 2, runner: IdleRunner()
			) { $0 }
		}
	}

	@Test("encode throws when the runner runs nothing")
	@available(iOS 18, macOS 15, *)
	func encodeThrowsWhenRunnerRunsNothing() throws {
		let image = try ConcurrentEncodeTests.image(width: 16, height: 16)
		#expect(throws: EncoderError.incompleteParallelRun) {
			_ = try Encoder.encode(image, distance: 1, runner: IdleRunner())
		}
	}
}
