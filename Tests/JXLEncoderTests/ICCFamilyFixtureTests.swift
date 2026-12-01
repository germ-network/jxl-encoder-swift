import Testing

@testable import JXLEncoder

/// Real profiles from each admitted family, embedded in libjpeg-turbo JPEGs,
/// recompress with the colour signal pinned cjxl writes, and a LUT profile
/// falls back.
@Suite("ICC families")
struct ICCFamilyFixtureTests {
	/// Each committed family profile is admitted with the colour space libjxl
	/// derives from it.
	@Test("real family profiles are admitted with their derived colour space")
	func realProfilesAdmittedWithDerivedColorSpace() throws {
		Issue.record("pending")
	}

	/// Each family JPEG recompresses with want_icc, the derived colour space
	/// and the verbatim profile, and the frame after the header is unchanged
	/// by the profile.
	@Test("real family profile JPEGs recompress carrying the profile")
	func realProfileJPEGsRecompress() throws {
		Issue.record("pending")
	}

	/// The image header through the coded ICC equals the bytes pinned cjxl
	/// -e 4 -j 1 writes for the same JPEG.
	@Test("the profiled header matches pinned cjxl")
	func profiledHeaderMatchesPinnedCJXL() throws {
		Issue.record("pending")
	}

	/// A real LUT-only profile, which libjxl accepts by evaluating its A2B0,
	/// falls back to the pixel path.
	@Test("a real LUT profile falls back")
	func realLUTProfileFallsBack() throws {
		Issue.record("pending")
	}
}
