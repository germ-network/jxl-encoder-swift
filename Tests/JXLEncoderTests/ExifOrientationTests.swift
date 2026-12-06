import Testing

@testable import JXLEncoder

/// The Exif orientation reader against libjxl's `InterpretExif`
/// (lib/jxl/base/exif.h:27-86), which decides the orientation a recompressed
/// JPEG declares.
@Suite("Exif orientation")
struct ExifOrientationTests {
	private static func u16(_ value: UInt16, littleEndian: Bool) -> [UInt8] {
		let bytes = [UInt8(value >> 8), UInt8(value & 0xFF)]
		return littleEndian ? bytes.reversed() : bytes
	}

	private static func u32(_ value: UInt32, littleEndian: Bool) -> [UInt8] {
		let bytes = [
			UInt8((value >> 24) & 0xFF),
			UInt8((value >> 16) & 0xFF),
			UInt8((value >> 8) & 0xFF),
			UInt8(value & 0xFF),
		]
		return littleEndian ? bytes.reversed() : bytes
	}

	private static func entry(
		tag: UInt16, type: UInt16, count: UInt32, value: UInt16, littleEndian: Bool
	) -> [UInt8] {
		u16(tag, littleEndian: littleEndian)
			+ u16(type, littleEndian: littleEndian)
			+ u32(count, littleEndian: littleEndian)
			+ u16(value, littleEndian: littleEndian)
			+ [0, 0]
	}

	private static func exifBlob(
		littleEndian: Bool,
		ifdOffset: UInt32 = 8,
		entries: [(tag: UInt16, type: UInt16, count: UInt32, value: UInt16)],
		trailingBytes: [UInt8] = [0]
	) -> [UInt8] {
		var blob: [UInt8] =
			littleEndian ? [0x49, 0x49, 0x2A, 0x00] : [0x4D, 0x4D, 0x00, 0x2A]
		blob += u32(ifdOffset, littleEndian: littleEndian)
		if ifdOffset > 8 {
			blob += [UInt8](repeating: 0, count: Int(ifdOffset) - 8)
		}
		blob += u16(UInt16(entries.count), littleEndian: littleEndian)
		for item in entries {
			blob += entry(
				tag: item.tag, type: item.type, count: item.count,
				value: item.value,
				littleEndian: littleEndian)
		}
		blob += trailingBytes
		return blob
	}

	/// Each guard with an observable boundary — bad byte-order magic, an IFD
	/// offset below 8 or too close to the end for its entry count, an entry
	/// that would end at or past the blob — reads as no orientation, and the
	/// boundary blob on the accepting side of each reads one.
	@Test("the blob guards match InterpretExif at every boundary")
	func guardsMatchInterpretExif() throws {
		// Accepting boundaries in both byte orders (offset 8, 1 byte after entry).
		for littleEndian in [false, true] {
			let minimal = Self.exifBlob(
				littleEndian: littleEndian,
				entries: [(0x0112, 3, 1, 6)],
				trailingBytes: [0])
			#expect(minimal.count == 23)
			#expect(JPEGParser.orientation(exif: minimal[...]) == 6)

			// Non-zero slice startIndex works identically.
			let padded = [0xAA, 0xBB] + minimal
			#expect(JPEGParser.orientation(exif: padded[2...]) == 6)

			// Entry ends at the exact end of the blob (t + 12 == end): rejected.
			let atEnd = Self.exifBlob(
				littleEndian: littleEndian,
				entries: [(0x0112, 3, 1, 6)],
				trailingBytes: [])
			#expect(atEnd.count == 22)
			#expect(JPEGParser.orientation(exif: atEnd[...]) == nil)

			// Two entries where the first is another tag and the second ends at end.
			let twoEntriesAtEnd = Self.exifBlob(
				littleEndian: littleEndian,
				entries: [(0x0100, 3, 1, 100), (0x0112, 3, 1, 6)],
				trailingBytes: [])
			#expect(JPEGParser.orientation(exif: twoEntriesAtEnd[...]) == nil)

			let twoEntriesValid = Self.exifBlob(
				littleEndian: littleEndian,
				entries: [(0x0100, 3, 1, 100), (0x0112, 3, 1, 6)],
				trailingBytes: [0])
			#expect(JPEGParser.orientation(exif: twoEntriesValid[...]) == 6)
		}

		// Bad magics (valid IFD follows, only the 4-byte TIFF magic differs).
		let validMM = Self.exifBlob(
			littleEndian: false, entries: [(0x0112, 3, 1, 6)], trailingBytes: [0])
		let validII = Self.exifBlob(
			littleEndian: true, entries: [(0x0112, 3, 1, 6)], trailingBytes: [0])
		for badMagic: [UInt8] in [
			[0x4D, 0x4D, 0x00, 0x2B],
			[0x49, 0x49, 0x2B, 0x00],
			[0x4D, 0x49, 0x00, 0x2A],
			[0x49, 0x4D, 0x2A, 0x00],
			[0x00, 0x00, 0x00, 0x00],
		] {
			var mm = validMM
			mm.replaceSubrange(0..<4, with: badMagic)
			#expect(JPEGParser.orientation(exif: mm[...]) == nil)
			var ii = validII
			ii.replaceSubrange(0..<4, with: badMagic)
			#expect(JPEGParser.orientation(exif: ii[...]) == nil)
		}

		// Short blobs (< 12 bytes).
		for length in 0..<12 {
			#expect(JPEGParser.orientation(exif: validMM.prefix(length)) == nil)
		}

		// IFD offset 6 (< 8): bytes 6..7 read as a tag count of 6 and a valid
		// orientation entry follows, so only the offset < 8 guard rejects it.
		var offset6: [UInt8] = [0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x06]
		offset6 += Self.entry(tag: 0x0112, type: 3, count: 1, value: 6, littleEndian: false)
		offset6 += [UInt8](repeating: 0, count: 64)
		#expect(JPEGParser.orientation(exif: offset6[...]) == nil)

		// IFD offset > blob size - 14 (and huge offset that would overflow 32-bit Int).
		var hugeOffset = validMM
		hugeOffset.replaceSubrange(4..<8, with: Self.u32(0xFFFF_FFFE, littleEndian: false))
		#expect(JPEGParser.orientation(exif: hugeOffset[...]) == nil)

		var outOfBoundsOffset = validMM
		outOfBoundsOffset.replaceSubrange(
			4..<8, with: Self.u32(UInt32(validMM.count - 13), littleEndian: false))
		#expect(JPEGParser.orientation(exif: outOfBoundsOffset[...]) == nil)
	}

	/// Only a SHORT, count 1, value 1...8 entry is an orientation; any other
	/// type, count or value reads as none, in both byte orders.
	@Test("only a SHORT count-1 value in 1...8 is an orientation", arguments: [false, true])
	func acceptsOnlyValidEntries(littleEndian: Bool) throws {
		for value: UInt16 in 1...8 {
			let blob = Self.exifBlob(
				littleEndian: littleEndian, entries: [(0x0112, 3, 1, value)])
			#expect(JPEGParser.orientation(exif: blob[...]) == Int(value))
		}

		// Out-of-range values: 0 and 9.
		for badValue: UInt16 in [0, 9, 100] {
			let blob = Self.exifBlob(
				littleEndian: littleEndian, entries: [(0x0112, 3, 1, badValue)])
			#expect(JPEGParser.orientation(exif: blob[...]) == nil)
		}

		// Wrong types (anything other than 3 = SHORT).
		for badType: UInt16 in [1, 2, 4, 5] {
			let blob = Self.exifBlob(
				littleEndian: littleEndian, entries: [(0x0112, badType, 1, 6)])
			#expect(JPEGParser.orientation(exif: blob[...]) == nil)
		}

		// Wrong counts (anything other than 1).
		for badCount: UInt32 in [0, 2, 4] {
			let blob = Self.exifBlob(
				littleEndian: littleEndian, entries: [(0x0112, 3, badCount, 6)])
			#expect(JPEGParser.orientation(exif: blob[...]) == nil)
		}
	}

	/// The first tag-0x0112 entry decides, and a later one is never consulted.
	@Test("the first orientation entry decides")
	func firstEntryDecides() throws {
		// First valid (6), second valid (3) -> 6.
		let bothValid = Self.exifBlob(
			littleEndian: false,
			entries: [(0x0112, 3, 1, 6), (0x0112, 3, 1, 3)])
		#expect(JPEGParser.orientation(exif: bothValid[...]) == 6)

		// First invalid (out-of-range value 9), second valid (6) -> nil.
		let invalidFirstValue = Self.exifBlob(
			littleEndian: false,
			entries: [(0x0112, 3, 1, 9), (0x0112, 3, 1, 6)])
		#expect(JPEGParser.orientation(exif: invalidFirstValue[...]) == nil)

		// First invalid (wrong type 4), second valid (6) -> nil.
		let invalidFirstType = Self.exifBlob(
			littleEndian: true,
			entries: [(0x0112, 4, 1, 6), (0x0112, 3, 1, 6)])
		#expect(JPEGParser.orientation(exif: invalidFirstType[...]) == nil)
	}

	/// The public reader takes the first Exif APP1 before the scan, as libjxl
	/// keeps the first Exif blob: one without a readable orientation reads as
	/// none even when a later APP1 carries one, and an Exif APP1 after the
	/// scan is not read.
	@Test("the public reader does not fall through to a later Exif APP1")
	func publicReaderUsesFirstExif() throws {
		let base = try JPEGParserTests.fixture("small_444")
		let validExif = PortableJPEGRecompressionTests.exifSegment(
			orientation: 6, littleEndian: false)

		func app1(_ payload: [UInt8]) -> [UInt8] {
			let length = payload.count + 2
			return [0xFF, 0xE1, UInt8(length >> 8), UInt8(length & 0xFF)] + payload
		}

		// Non-Exif APP1 (XMP) before a valid Exif APP1 is skipped.
		let xmp = app1(Array("http://ns.adobe.com/xap/1.0/\0<x/>".utf8))
		let xmpThenExif = Array(base[0..<2]) + xmp + validExif + Array(base[2...])
		#expect(JPEGParser.exifOrientation(xmpThenExif) == 6)

		// An APP1 whose payload is exactly "Exif\0\0" (length == 6, not > 6) is not an Exif blob.
		let emptyExifTag = app1(Array("Exif\0\0".utf8))
		let emptyTagThenExif =
			Array(base[0..<2]) + emptyExifTag + validExif + Array(base[2...])
		#expect(JPEGParser.exifOrientation(emptyTagThenExif) == 6)

		// First Exif APP1 has > 6 bytes but unreadable orientation -> nil, no fall-through.
		let invalidExif = app1(
			Array("Exif\0\0".utf8)
				+ Self.exifBlob(littleEndian: false, entries: [(0x0112, 3, 1, 9)]))
		let invalidThenValid =
			Array(base[0..<2]) + invalidExif + validExif + Array(base[2...])
		#expect(JPEGParser.exifOrientation(invalidThenValid) == nil)

		// First Exif APP1 has valid TIFF without orientation tag -> nil, no fall-through.
		let noTagExif = app1(
			Array("Exif\0\0".utf8)
				+ Self.exifBlob(littleEndian: false, entries: [(0x0100, 3, 1, 100)])
		)
		let noTagThenValid = Array(base[0..<2]) + noTagExif + validExif + Array(base[2...])
		#expect(JPEGParser.exifOrientation(noTagThenValid) == nil)

		// Valid Exif APP1 after SOS (before EOI) is ignored by the public pre-scan reader.
		let eoiIndex = try #require(
			base.indices.dropLast().last { base[$0] == 0xFF && base[$0 + 1] == 0xD9 })
		let afterSOS =
			Array(base[..<eoiIndex]) + validExif + Array(base[eoiIndex...])
		#expect(JPEGParser.exifOrientation(afterSOS) == nil)
	}
}
