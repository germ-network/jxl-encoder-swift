//
//  ImageHeader.swift
//  JXLEncoder
//
//  Follows libjxl's `WriteCodestreamHeaders` (lib/jxl/enc_fields.cc): signature +
//  image metadata. The header is part of the bare codestream; images that need
//  level 10 are wrapped in an ISOBMFF container by `JXLContainer.file`.
//

/// How the decoder should interpret the sample values it reconstructs.
enum TransferFunction: Sendable {
	/// Serves the full-libjxl linear crosscheck, whose input is already linear
	/// (Reference/harness/src/cmd_encode.cc:57). Production never signals it.
	case linear
	/// What production always signals: input arrives as 8-bit sRGB, so the
	/// decoder should hand back sRGB rather than 16-bit linear.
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

	/// The limits `VerifyLevelSettings` enforces (encode.cc:569-572): each side
	/// at most 2^30, the area at most 2^40.
	static let maxDimension = 1 << 30
	static let maxArea: UInt64 = 1 << 40

	/// Writes the codestream signature and image metadata. The colour encoding
	/// is always sRGB. `xybEncoded` is false when the frame carries a JPEG's own
	/// YCbCr coefficients rather than XYB; it also decides whether the frame
	/// header carries a colour-transform field at all, so the two must agree.
	public static func write(
		width: Int,
		height: Int,
		xybEncoded: Bool = true,
		/// The sample type the input arrives in; the header declares it, as
		/// libjxl copies the input's bit depth (encode.cc:1316-1333).
		sampleFormat: SampleFormat = .uint8,
		to writer: inout BitWriter
	) throws {
		try write(
			width: width, height: height, transferFunction: .sRGB,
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
		/// its exact bytes; nil keeps the enumerated sRGB encoding. The
		/// header's `color_space` is the profile's (RGB, Gray or Unknown), not
		/// `isGrayscale`, as libjxl derives it from the profile. Follows
		/// libjxl encode.cc:816-829, which writes `WriteICC` before padding.
		/// Any `xybEncoded` is allowed, as upstream permits both. Throws
		/// `unsupportedICCProfile` when libjxl's reader would reject the coded
		/// profile.
		iccProfile: ICCProfile? = nil,
		/// The EXIF orientation, 1...8, the decoder applies when it displays the
		/// image. Anything other than 1 makes the metadata carry extra fields and
		/// a default tone mapping, as libjxl does (image_metadata.cc:296-313,
		/// :344-346).
		orientation: Int = 1,
		to writer: inout BitWriter
	) throws {
		precondition((1...8).contains(orientation), "orientation must be in 1...8")
		guard width > 0, height > 0 else { throw EncoderError.emptyImage }
		guard width <= maxDimension, height <= maxDimension,
			UInt64(width) * UInt64(height) <= maxArea
		else {
			throw EncoderError.imageTooLarge(width: width, height: height)
		}

		writer.write(8, 0xFF)
		writer.write(8, codestreamMarker)

		try SizeHeader(width: width, height: height).write(to: &writer)

		// ColorEncoding is all_default when it equals upstream's default: RGB, no
		// profile, D65, sRGB primaries, sRGB transfer, relative intent (the
		// intent written below). color_encoding_internal.cc:145-149.
		let defaultColorEncoding =
			iccProfile == nil && !isGrayscale && transferFunction == .sRGB
		// libjxl's `modular_16_bit_buffer_sufficient` for an input of this
		// format (encode.cc:1328-1331): XYB output never needs more.
		let bitsPerSample = sampleFormat == .uint8 ? 8 : 32
		let modular16 = xybEncoded || bitsPerSample <= 12
		// ImageMetadata is all_default when every field is, which at 8-bit
		// integer samples is exactly XYB (which implies modular16) with a default
		// colour encoding and identity orientation
		// (image_metadata.cc:283-297).
		let extraFields = orientation != 1
		if xybEncoded && sampleFormat == .uint8 && defaultColorEncoding && !extraFields {
			writer.write(1, 1)  // all default image metadata
		} else {
			writer.write(1, 0)  // not all default image metadata
			writer.write(1, extraFields ? 1 : 0)  // extra fields
			if extraFields {
				writer.write(3, UInt64(orientation - 1))
				writer.write(1, 0)  // no intrinsic size
				writer.write(1, 0)  // no preview
				writer.write(1, 0)  // no animation
			}
			switch sampleFormat {
			case .uint8:
				writer.write(1, 0)  // integer samples
				writer.write(2, 0)  // 8 bits per sample
			case .float32:
				writer.write(1, 1)  // floating point samples
				writer.write(2, 0)  // 32 bits per sample
				writer.write(4, 7)  // 8 exponent bits
			}
			writer.write(1, modular16 ? 1 : 0)  // modular 16 bit sufficient
			writer.write(2, 0)  // no extra channels
			writer.write(1, xybEncoded ? 1 : 0)  // xyb encoded
			if defaultColorEncoding {
				writer.write(1, 1)  // all default color encoding
			} else {
				writer.write(1, 0)  // not all default color encoding
				writer.write(1, iccProfile == nil ? 0 : 1)  // want icc
				// Enum-coded (fields.h:206-215): values 0 and 1 in the selector, 2...17 as 2 + 4 bits.
				let colorSpace =
					iccProfile?.colorSpace.rawValue ?? (isGrayscale ? 1 : 0)
				if colorSpace < 2 {
					writer.write(2, UInt64(colorSpace))
				} else {
					writer.write(2, 2)
					writer.write(4, UInt64(colorSpace - 2))
				}
				// color_encoding_internal.cc:158 skips the enums under want_icc.
				if iccProfile == nil {
					writer.write(2, 1)  // D65 white point
					if !isGrayscale {
						writer.write(2, 1)  // sRGB primaries
					}
					writer.write(1, 0)  // no gamma
					writer.write(2, 2)  // transfer selector bits (2 .. 17)
					writer.write(4, transferFunction.enumValue - 2)
					writer.write(2, 1)  // relative rendering intent
				}
			}
			if extraFields {
				writer.write(1, 1)  // all default tone mapping
			}
			writer.write(2, 0)  // no extensions
		}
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
			guard width > 0, height > 0 else { throw EncoderError.emptyImage }
			guard width <= UInt32.max, height <= UInt32.max else {
				throw EncoderError.imageTooLarge(width: width, height: height)
			}
			self.width = width
			self.height = height
			// FindAspectRatio: the first of kRatios whose truncated product equals
			// the width, else 0 (headers.cc:21-55).
			let ratios: [(num: UInt64, den: UInt64)] = [
				(1, 1), (12, 10), (4, 3), (3, 2), (16, 9), (5, 4), (2, 1),
			]
			let match = ratios.firstIndex {
				UInt32(truncatingIfNeeded: UInt64(height) * $0.num / $0.den)
					== UInt32(width)
			}
			ratio = match.map { $0 + 1 } ?? 0
			isSmall =
				height <= 256 && height % 8 == 0
				&& (ratio != 0 || (width <= 256 && width % 8 == 0))
		}

		/// The field order of `VisitFields` (headers.cc:129-153).
		func write(to writer: inout BitWriter) {
			let sizeDistributions: [(offset: UInt32, bitCount: Int)] = [
				(1, 9), (1, 13), (1, 18), (1, 30),
			]
			writer.write(1, isSmall ? 1 : 0)
			if isSmall {
				writer.write(5, UInt64(height / 8 - 1))
			} else {
				writer.writeU32(UInt32(height), sizeDistributions)
			}
			writer.write(3, UInt64(ratio))
			if ratio == 0 {
				if isSmall {
					writer.write(5, UInt64(width / 8 - 1))
				} else {
					writer.writeU32(UInt32(width), sizeDistributions)
				}
			}
		}
	}
}
