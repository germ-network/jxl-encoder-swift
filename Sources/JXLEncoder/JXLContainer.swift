//
//  JXLContainer.swift
//  JXLEncoder
//
//  The ISOBMFF container libjxl writes around a recompressed JPEG's codestream
//  so a decoder can rebuild the original file (lib/jxl/encode.cc).
//

enum JXLContainer {
	/// The box types this container writes.
	enum BoxType: String {
		case ftyp, jxll, jxlp, jbrd, brob
		case exif = "Exif"
		case xml = "xml "
	}

	/// One ISOBMFF box: the 4-byte big-endian size including this 8-byte
	/// header, the type, then `contents`.
	static func box(_ type: BoxType, _ contents: [UInt8]) -> [UInt8] {
		let size = contents.count + 8
		precondition(size <= Int(UInt32.max), "box needs the large-size header")
		return withUnsafeBytes(of: UInt32(size).bigEndian, Array.init)
			+ Array(type.rawValue.utf8) + contents
	}

	/// Whether libjxl signals level 10 for this image: a side over 2^18, more
	/// than 2^28 pixels, or an ICC profile over 2^22 bytes.
	static func requiresLevel10(width: Int, height: Int, iccByteCount: Int) -> Bool {
		max(width, height) > 1 << 18 || width * height > 1 << 28
			|| iccByteCount > 1 << 22
	}

	/// The signature and `ftyp`, `jxll` when `requiresLevel10`, `header` as the
	/// first `jxlp`, the `jbrd` box, the `Exif` and `xml ` metadata as `brob`
	/// boxes when present, and `frame` as the last `jxlp`, in libjxl's order.
	static func jpegReconstruction(
		header: ArraySlice<UInt8>, frame: ArraySlice<UInt8>,
		reconstruction: JPEGReconstruction, requiresLevel10: Bool
	) -> [UInt8] {
		preconditionFailure("not built")
	}
}
