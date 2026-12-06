//
//  JXLContainer.swift
//  JXLEncoder
//
//  The ISOBMFF container libjxl writes around a codestream: for a recompressed
//  JPEG, so a decoder can rebuild the original file, and for any image that
//  needs level 10, to carry the jxll box (lib/jxl/encode.cc).
//

enum JXLContainer {
	/// The box types this container writes.
	enum BoxType: String {
		case ftyp, jxll, jxlc, jxlp, jbrd, brob
		case exif = "Exif"
		case xml = "xml "
	}

	/// One ISOBMFF box: its header, then `contents`.
	static func box(_ type: BoxType, _ contents: [UInt8], large: Bool = false) -> [UInt8] {
		boxHeader(type, contentCount: contents.count, large: large) + contents
	}

	/// The 8-byte header (big-endian size including the header, then the type),
	/// or the 16-byte form (size field 1, the type, then a 64-bit size) when
	/// `large` or when the size does not fit 32 bits.
	static func boxHeader(_ type: BoxType, contentCount: Int, large: Bool) -> [UInt8] {
		let name = Array(type.rawValue.utf8)
		if !large && UInt64(contentCount) < smallBoxLimit {
			return bigEndian(UInt32(contentCount + 8)) + name
		}
		return [0, 0, 0, 1] + name + bigEndian(UInt64(contentCount) + 16)
	}

	/// Box contents of this size or more need the 16-byte header.
	private static let smallBoxLimit: UInt64 = (1 << 32) - 8

	private static func bigEndian<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
		(0..<T.bitWidth / 8).map {
			UInt8(truncatingIfNeeded: value >> (T.bitWidth - 8 - 8 * $0))
		}
	}

	/// libjxl's estimate of whether the box holding the frame needs the 16-byte
	/// header: 1 MiB plus 24 bits per sample of every channel reaching
	/// 2^32 - 8 bytes.
	static func frameNeedsLargeBox(width: Int, height: Int, channels: Int) -> Bool {
		let bits = UInt64(width) * UInt64(height) * UInt64(channels) * 24
		return 0x10_0000 + (bits >> 3) >= smallBoxLimit
	}

	/// What a writer returns for `codestream`: the codestream itself when the
	/// image fits level 5, otherwise the signature, `ftyp`, `jxll` (10) and the
	/// codestream in one `jxlc` box.
	static func file(
		codestream: [UInt8], width: Int, height: Int, channels: Int, iccByteCount: Int
	) -> [UInt8] {
		guard requiresLevel10(width: width, height: height, iccByteCount: iccByteCount)
		else {
			return codestream
		}
		return JXLSignature.container + ftyp + box(.jxll, [10])
			+ box(
				.jxlc, codestream,
				large: frameNeedsLargeBox(
					width: width, height: height, channels: channels))
	}

	/// The channel count libjxl's size estimate uses for a JPEG: its colour
	/// encoding's, which an admitted profile sets.
	static func channels(of transcode: JPEGTranscode) -> Int {
		let isGray =
			transcode.iccProfile.map { $0.colorSpace == .gray } ?? transcode.isGrayscale
		return isGray ? 1 : 3
	}

	private static let ftyp = box(
		.ftyp, Array("jxl ".utf8) + [0, 0, 0, 0] + Array("jxl ".utf8))

	/// Whether libjxl signals level 10 for this image: a side over 2^18, more
	/// than 2^28 pixels, or an ICC profile over 2^22 bytes.
	static func requiresLevel10(width: Int, height: Int, iccByteCount: Int) -> Bool {
		max(width, height) > 1 << 18 || width * height > 1 << 28
			|| iccByteCount > 1 << 22
	}

	/// The signature and `ftyp`, `jxll` when `requiresLevel10`, `header` as the
	/// first `jxlp`, the `jbrd` box, the `Exif` and `xml ` metadata as `brob`
	/// boxes when present, and `frame` as the last `jxlp` (with the 16-byte
	/// header when `largeFrame`), in libjxl's order.
	static func jpegReconstruction(
		header: ArraySlice<UInt8>, frame: ArraySlice<UInt8>,
		reconstruction: JPEGReconstruction, requiresLevel10: Bool, largeFrame: Bool
	) -> [UInt8] {
		var out = JXLSignature.container
		out += ftyp
		if requiresLevel10 { out += box(.jxll, [10]) }
		out += box(.jxlp, [0, 0, 0, 0] + header)
		out += box(.jbrd, reconstruction.jbrd)
		if let exif = reconstruction.exif {
			out += brob(.exif, [0, 0, 0, 0] + exif)
		}
		if let xmp = reconstruction.xmp, !xmp.isEmpty {
			out += brob(.xml, xmp)
		}
		return out + box(.jxlp, [0x80, 0, 0, 1] + frame, large: largeFrame)
	}

	/// A `brob` box: the wrapped type's four characters, then the contents
	/// Brotli-compressed.
	private static func brob(_ type: BoxType, _ contents: [UInt8]) -> [UInt8] {
		box(.brob, Array(type.rawValue.utf8) + BrotliEncoder.compress(contents))
	}
}
