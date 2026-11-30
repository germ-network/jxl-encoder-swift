//
//  ImageHeader.swift
//  JXLEncoder
//
//  Port of the codestream signature + image metadata written by libjxl-tiny's
//  encoder/enc_file.cc. Bare codestream only — no ISOBMFF container, which
//  ImageIO on macOS/iOS accepts directly.
//

/// How the decoder should interpret the sample values it reconstructs.
public enum TransferFunction: Sendable {
	/// What libjxl-tiny hardcodes. Kept so output stays byte-comparable with
	/// the reference encoder during differential testing.
	case linear
	/// Production default: input arrives as 8-bit sRGB, so the decoder should
	/// hand back sRGB rather than 16-bit linear.
	case sRGB

	var enumValue: UInt64 {
		switch self {
		case .linear: 8
		case .sRGB: 13
		}
	}
}

/// The sample type the encoder's input arrives in, which libjxl copies into
/// `BitDepth` (encode.cc:1316-1333). For XYB it is metadata only.
public enum SampleFormat: Sendable {
	/// 8-bit integer samples: `ImageBuffer` input.
	case uint8
	/// 32-bit IEEE float samples (8 exponent bits).
	case float32
}

public enum ImageHeader {
	/// Reserved by ISO/IEC 10918-1; the 0xFF prefix also rules out 7-bit
	/// transmission damage.
	static let codestreamMarker: UInt64 = 0x0A

	static let maxDimension = 0x3FFF_FFFF

	public static func write(
		width: Int,
		height: Int,
		transferFunction: TransferFunction,
		/// False when the frame carries a JPEG's own YCbCr coefficients rather
		/// than XYB. It also decides whether the frame header carries a
		/// colour-transform field at all, so the two must agree.
		xybEncoded: Bool = true,
		/// The sample type the input arrives in; the header declares it, as
		/// libjxl copies the input's bit depth (encode.cc:1316-1333).
		sampleFormat: SampleFormat = .uint8,
		to writer: inout BitWriter
	) throws {
		try write(
			width: width, height: height, transferFunction: transferFunction,
			xybEncoded: xybEncoded, isGrayscale: false, sampleFormat: sampleFormat,
			to: &writer)
	}

	static func write(
		width: Int,
		height: Int,
		transferFunction: TransferFunction,
		xybEncoded: Bool,
		isGrayscale: Bool,
		/// libjxl's `BitDepth` default, and what every `ImageBuffer` holds.
		sampleFormat: SampleFormat = .uint8,
		/// A profile to code after the transform data, so a decoder recovers
		/// its exact bytes; nil keeps the enumerated sRGB encoding. Requires
		/// `isGrayscale == false`: an admitted profile is always RGB. Follows
		/// libjxl encode.cc:816-829, which writes `WriteICC` before padding.
		/// Any `xybEncoded` is allowed, as upstream permits both. Throws
		/// `unsupportedICCProfile` when libjxl's reader would reject the coded
		/// profile.
		iccProfile: ICCProfile? = nil,
		to writer: inout BitWriter
	) throws {
		precondition(
			iccProfile == nil || !isGrayscale, "an admitted ICC profile is always RGB")
		guard width > 0, height > 0 else { throw EncoderError.emptyImage }
		guard width <= maxDimension, height <= maxDimension else {
			throw EncoderError.imageTooLarge(width: width, height: height)
		}

		writer.write(8, 0xFF)
		writer.write(8, codestreamMarker)

		writer.write(1, 0)  // not small
		writeSize(height, to: &writer)
		writer.write(3, 0)  // no aspect ratio shortcut
		writeSize(width, to: &writer)

		writer.write(1, 0)  // not all default image metadata
		writer.write(1, 0)  // no extra fields
		if xybEncoded {
			writer.write(1, 1)  // floating point samples
			writer.write(2, 0)  // 32 bits per sample
			writer.write(4, 7)  // 8 exponent bits
			writer.write(1, 0)  // modular 16 bit sufficient
		} else {
			// A JPEG transcode carries 8-bit samples in their original colour
			// space, and the sample format is how the decoder learns what range
			// the reconstructed values live in. Declaring the XYB path's float32
			// here leaves every coefficient correct and every pixel wrong, which
			// is exactly what it did.
			writer.write(1, 0)  // integer samples
			writer.write(2, 0)  // 8 bits per sample
			writer.write(1, 1)  // modular 16 bit sufficient
		}
		writer.write(2, 0)  // no extra channels
		writer.write(1, xybEncoded ? 1 : 0)  // xyb encoded
		writer.write(1, 0)  // not all default color encoding
		writer.write(1, iccProfile == nil ? 0 : 1)  // want icc
		writer.write(2, isGrayscale ? 1 : 0)  // color space
		// color_encoding_internal.cc:158 skips the enums under want_icc.
		if iccProfile == nil {
			writer.write(2, 1)  // D65 white point
			if !isGrayscale {
				writer.write(2, 1)  // sRGB primaries
			}
			writer.write(1, 0)  // no gamma
			writer.write(2, 2)  // transfer function selector bits (2 .. 17)
			writer.write(4, transferFunction.enumValue - 2)
			writer.write(2, 1)  // relative rendering intent
		}
		writer.write(2, 0)  // no extensions
		writer.write(1, 1)  // all default transform data
		if let iccProfile, !ICCCodec.write(iccProfile, to: &writer) {
			throw EncoderError.unsupportedICCProfile
		}
		writer.zeroPadToByte()
	}

	/// libjxl `SizeHeader` (headers.cc:21-153): `Set` picks the small (div8)
	/// form and a fixed aspect ratio, and `VisitFields` fixes their order.
	struct SizeHeader: Equatable {
		let width: Int
		let height: Int
		/// Index 1...7 into upstream's `kRatios`; 0 sends the width.
		let ratio: Int
		let isSmall: Bool

		/// Throws `emptyImage` for a zero side. Dimension limits are the
		/// caller's (`ImageHeader.write`).
		init(width: Int, height: Int) throws {
			fatalError("not yet translated")
		}

		func write(to writer: inout BitWriter) {
			fatalError("not yet translated")
		}
	}

	static func writeSize(_ size: Int, to writer: inout BitWriter) {
		let value = UInt64(size - 1)
		for (selector, bits) in [9, 13, 18, 30].enumerated() {
			if value < (UInt64(1) << UInt64(bits)) {
				writer.write(2, UInt64(selector))
				writer.write(bits, value)
				return
			}
		}
	}
}
