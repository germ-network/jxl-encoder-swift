import Testing

@testable import JXLEncoder

/// The Exif orientation reader against libjxl's `InterpretExif`
/// (lib/jxl/base/exif.h:27-86), which decides the orientation a recompressed
/// JPEG declares.
@Suite("Exif orientation")
struct ExifOrientationTests {
	/// Each guard with an observable boundary — bad byte-order magic, an IFD
	/// offset below 8 or too close to the end for its entry count, an entry
	/// that would end at or past the blob — reads as no orientation, and the
	/// boundary blob on the accepting side of each reads one.
	@Test("the blob guards match InterpretExif at every boundary")
	func guardsMatchInterpretExif() throws {
		Issue.record("pending")
	}

	/// Only a SHORT, count 1, value 1...8 entry is an orientation; any other
	/// type, count or value reads as none, in both byte orders.
	@Test("only a SHORT count-1 value in 1...8 is an orientation", arguments: [false, true])
	func acceptsOnlyValidEntries(littleEndian: Bool) throws {
		Issue.record("pending")
	}

	/// The first tag-0x0112 entry decides, and a later one is never consulted.
	@Test("the first orientation entry decides")
	func firstEntryDecides() throws {
		Issue.record("pending")
	}

	/// The public reader takes the first Exif APP1 before the scan, as libjxl
	/// keeps the first Exif blob: one without a readable orientation reads as
	/// none even when a later APP1 carries one, and an Exif APP1 after the
	/// scan is not read.
	@Test("the public reader does not fall through to a later Exif APP1")
	func publicReaderUsesFirstExif() throws {
		Issue.record("pending")
	}
}
