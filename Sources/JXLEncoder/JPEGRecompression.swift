//
//  JPEGRecompression.swift
//  JXLEncoder
//
//  Portable entry points for platform shims: recognise JPEG XL that needs no
//  work, and take a JPEG down the coefficient path when it can.
//

/// Recognises JPEG XL by its signature: the bare codestream or the ISOBMFF
/// container.
public enum JXLSignature {
	static let codestream: [UInt8] = [0xFF, 0x0A]
	static let container: [UInt8] = [
		0x00, 0x00, 0x00, 0x0C, 0x4A, 0x58, 0x4C, 0x20, 0x0D, 0x0A, 0x87, 0x0A,
	]

	public static func matches(_ data: [UInt8]) -> Bool {
		data.starts(with: codestream) || data.starts(with: container)
	}
}

extension Encoder {
	/// Re-codes a JPEG from its own quantized coefficients into libjxl's JPEG
	/// container, whose `jbrd` box lets a decoder rebuild the original file byte
	/// for byte, or returns nil if this one cannot take that path.
	///
	/// A non-JPEG, unsupported layout, ICC profile outside the admitted family
	/// or one whose coded form libjxl's reader would reject, or a JPEG that
	/// `jbrd` cannot express (including irregular ICC chunking), returns nil so
	/// the caller can decode and re-encode the pixels instead. RGB and YCbCr
	/// inputs use the coefficient path when all RGB components are 1×1; an
	/// admitted profile is carried into the codestream. The codestream header
	/// declares the orientation read from the source's first Exif APP1 segment
	/// (`1...8`, defaulting to `1`), and the Exif box preserves the original
	/// metadata.
	public static func recompressJPEG(
		_ data: [UInt8],
		maxCoefficientBytes: Int = JPEGParser.defaultMaxCoefficientBytes
	) -> [UInt8]? {
		guard data.count >= 2, data[0] == 0xFF, data[1] == 0xD8 else { return nil }
		do {
			let image = try JPEGParser.parse(
				data, maxCoefficientBytes: maxCoefficientBytes)
			let transcode = try JPEGTranscode(image)
			let (bytes, headerByteCount) = try encodeJPEGCodestream(transcode)
			return JXLContainer.jpegReconstruction(
				header: bytes[..<headerByteCount], frame: bytes[headerByteCount...],
				reconstruction: try JPEGReconstruction(transcode),
				requiresLevel10: JXLContainer.requiresLevel10(
					width: transcode.width, height: transcode.height,
					iccByteCount: transcode.iccProfile?.bytes.count ?? 0),
				largeFrame: JXLContainer.frameNeedsLargeBox(
					width: transcode.width, height: transcode.height,
					channels: JXLContainer.channels(of: transcode)))
		} catch {
			return nil
		}
	}
}
