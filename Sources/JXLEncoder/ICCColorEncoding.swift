//
//  ICCColorEncoding.swift
//  JXLEncoder
//
//  The transfer function libjxl's `JxlCmsSetFieldsFromICC` detects for a
//  profile without an applied 'cicp': `DetectTransferFunction` and
//  `IsApproximatelyEqual` (lib/jxl/cms/jxl_cms.cc:521-583), which compare the
//  profile with the profile `MaybeCreateProfile` (lib/jxl/cms/jxl_cms_internal.h:
//  970-1156) writes for each candidate transfer function.
//

/// The fields of libjxl's `ColorEncoding` that `JxlCmsSetFieldsFromICC` has
/// derived from a profile when it detects the transfer function: the colour
/// space and the white point and primaries as `SetWhitePoint` and
/// `SetPrimaries` store them (lib/jxl/cms/color_encoding_cms.h:399-484).
struct ICCColorEncoding: Equatable, Sendable {
	let whitePoint: WhitePoint
	/// Nil for Gray, which has no primaries. libjxl's Unknown colour space
	/// never matches a candidate, because `MaybeCreateProfile` fails for it.
	let primaries: Primaries?

	/// x and y as `Customxy` stores them, in millionths.
	struct Chromaticity: Equatable, Sendable {
		let x: Int32
		let y: Int32
	}

	enum WhitePoint: Equatable, Sendable {
		case d65, e, dci
		case custom(Chromaticity)
	}

	enum Primaries: Equatable, Sendable {
		case sRGB, bt2100, p3
		case custom(red: Chromaticity, green: Chromaticity, blue: Chromaticity)
	}

	/// libjxl's transfer functions in the order `DetectTransferFunction` tries
	/// them: the gamma pre-check, then `Values<TransferFunction>` without
	/// Unknown (lib/jxl/cms/color_encoding_cms.h:76-85).
	enum TransferFunction: Equatable, Sendable {
		/// `CustomTransferFunction`'s stored gamma, `roundf(g * 1e7)`.
		case gamma(tenMillionths: UInt32)
		case bt709, linear, sRGB, pq, dci, hlg

		/// The enum candidates in `Values<TransferFunction>` order.
		static let detectionOrder: [TransferFunction] = [
			.bt709, .linear, .sRGB, .pq, .dci, .hlg,
		]

		/// `CustomTransferFunction::SetGamma`
		/// (lib/jxl/cms/color_encoding_cms.h:251-271): nil outside
		/// [1/8192, 1], Linear or DCI within 1e-3 of 1 or 1/2.6, else a gamma.
		init?(gamma: Double) {
			fatalError("not yet implemented")
		}
	}

	/// The encoding `SetWhitePoint` and `SetPrimaries` make of an unadapted
	/// white point and, unless Gray, primaries that `ICCProfile` has already
	/// found storable: each snaps to a named value within 1e-3 or is stored as
	/// `Customxy`.
	init(whitePoint: (x: Double, y: Double), primaries: [(x: Double, y: Double)]?) {
		fatalError("not yet implemented")
	}

	/// The source `skcms_Parse` makes of the profile `MaybeCreateProfile`
	/// writes for this encoding and `transfer`, or nil where it fails. A PQ or
	/// HLG candidate that `CanToneMap` accepts carries a 'cicp' tag and
	/// evaluates through skcms's PQ or HLG curve; any other PQ or HLG candidate
	/// carries a 64-entry 'curv'.
	func candidate(for transfer: TransferFunction) -> ICCSource? {
		fatalError("not yet implemented")
	}

	/// `DetectTransferFunction`: the first candidate `profile` is approximately
	/// equal to, or nil for Unknown. The gamma pre-check reads the first TRC's
	/// parametric curve for every channel, as upstream's `trc->` does, and fits
	/// no table curve (no `skcms_ApproximateCurve`).
	func transferFunction(of profile: ICCParsedProfile) -> TransferFunction? {
		fatalError("not yet implemented")
	}
}
