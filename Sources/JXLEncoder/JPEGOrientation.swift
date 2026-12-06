//
//  JPEGOrientation.swift
//  JXLEncoder
//
//  Follows libjxl's `InterpretExif` (lib/jxl/base/exif.h) and first-Exif
//  APP1 check (lib/jxl/jpeg/enc_jpeg_data.cc) to read the orientation a
//  JPEG declares.
//

extension JPEGParser {
	/// The EXIF orientation (IFD0 tag 0x0112) read with libjxl's
	/// `InterpretExif` rules, or nil when none is declared or the metadata
	/// cannot be read.
	///
	/// Only the segments before the first scan are searched, and the first
	/// APP1 whose payload is longer than 6 bytes and begins with `Exif\0\0` is
	/// authoritative with no fall-through to later APP1 segments. The encoder's
	/// lossless path instead reads the first Exif APP1 anywhere in the file.
	public static func exifOrientation(_ data: [UInt8]) -> Int? {
		guard data.count >= 4, data[0] == 0xFF, data[1] == 0xD8 else { return nil }
		var index = 2
		while index + 4 <= data.count {
			guard data[index] == 0xFF else { return nil }
			let marker = data[index + 1]
			// Fill bytes, and standalone markers that carry no length.
			if marker == 0xFF {
				index += 1
				continue
			}
			if marker == 0x01 || (0xD0...0xD7).contains(marker) {
				index += 2
				continue
			}
			// SOS or EOI: nothing further ahead is metadata.
			if marker == 0xDA || marker == 0xD9 { return nil }
			let length = Int(data[index + 2]) << 8 | Int(data[index + 3])
			let payload = index + 4
			let end = index + 2 + length
			guard length >= 2, end <= data.count else { return nil }
			if marker == 0xE1, let exif = exifPayload(data[payload..<end]) {
				return orientation(exif: exif)
			}
			index = end
		}
		return nil
	}

	static let exifTag: [UInt8] = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]  // "Exif\0\0"

	/// Returns the TIFF slice after `Exif\0\0` when an APP1 payload carries a
	/// non-empty Exif block. This is libjxl's `DetectBlobs` test, and it is
	/// equivalent to `SetBlobsFromJpegData`'s `>=` test (enc_jpeg_data.cc:384-386):
	/// there, an empty block leaves the Exif blob empty, so a later block
	/// still counts as first.
	static func exifPayload(_ app1Payload: ArraySlice<UInt8>) -> ArraySlice<UInt8>? {
		guard app1Payload.count > exifTag.count, app1Payload.starts(with: exifTag) else {
			return nil
		}
		return app1Payload.dropFirst(exifTag.count)
	}

	/// libjxl's `InterpretExif` (lib/jxl/base/exif.h:27-86): the IFD0
	/// orientation of an Exif blob (the TIFF data after `Exif\0\0`), or nil
	/// where libjxl would leave the orientation unchanged.
	static func orientation(exif: ArraySlice<UInt8>) -> Int? {
		guard exif.count >= 12 else { return nil }
		let base = exif.startIndex
		let magic =
			UInt32(exif[base])
			| (UInt32(exif[base + 1]) << 8)
			| (UInt32(exif[base + 2]) << 16)
			| (UInt32(exif[base + 3]) << 24)
		let bigEndian: Bool
		if magic == 0x2A00_4D4D {
			bigEndian = true
		} else if magic == 0x002A_4949 {
			bigEndian = false
		} else {
			return nil
		}

		func load16(_ index: Int) -> UInt16 {
			let i = base + index
			return bigEndian
				? (UInt16(exif[i]) << 8) | UInt16(exif[i + 1])
				: UInt16(exif[i]) | (UInt16(exif[i + 1]) << 8)
		}
		func load32(_ index: Int) -> UInt32 {
			let i = base + index
			return bigEndian
				? (UInt32(exif[i]) << 24) | (UInt32(exif[i + 1]) << 16)
					| (UInt32(exif[i + 2]) << 8) | UInt32(exif[i + 3])
				: UInt32(exif[i]) | (UInt32(exif[i + 1]) << 8)
					| (UInt32(exif[i + 2]) << 16) | (UInt32(exif[i + 3]) << 24)
		}

		let offset = UInt64(load32(4))
		let size = UInt64(exif.count)
		if size < 12 + offset + 2 || offset < 8 { return nil }
		var cursor = Int(offset)
		if offset + 2 >= size { return nil }
		var tagCount = load16(cursor)
		cursor += 2
		var orientationOffset: Int?
		while tagCount > 0 {
			if cursor + 12 >= exif.count { return nil }
			let tag = load16(cursor)
			cursor += 2
			if tag == 0x0112 {
				orientationOffset = cursor
				break
			}
			cursor += 10
			tagCount -= 1
		}

		guard let pos = orientationOffset else { return nil }
		let type = load16(pos)
		let count = load32(pos + 2)
		let value = load16(pos + 6)
		guard type == 3, count == 1, (1...8).contains(value) else { return nil }
		return Int(value)
	}
}
