//
//  FrameAssembly.swift
//  JXLEncoder
//
//  Follows libjxl's frame-level writers: `MakeFrameHeader`, `EncodeGlobalACInfo`
//  (lib/jxl/enc_frame.cc) and `WriteTocSizes` (lib/jxl/enc_toc.cc), with the
//  sections assembled in the order below.
//
//  A frame is a header followed by a table of contents and then independently
//  decodable sections: DC global, one per DC group, AC global, one per AC group.
//

enum FrameAssembly {
	/// How the frame's colour is coded, which determines its transform bit,
	/// optional chroma sampling fields, and quant-matrix scales.
	public enum ColorMode: Equatable, Sendable {
		/// XYB, the pixel path. The image header's `xyb_encoded` bit already says
		/// so, so the frame header carries no colour-transform field.
		case xyb(xQuantMatrixScale: UInt32)
		/// YCbCr, carrying a JPEG's own coefficients. The scales are XYB-only and
		/// must be left out, not written as their defaults.
		case ycbcr(subsampling: ChromaSubsampling)
		case rgb
	}

	struct LoopFilter: Equatable, Sendable {
		let gaborish: Bool
		let epfIterations: UInt32

		init(gaborish: Bool, epfIterations: UInt32) {
			precondition(epfIterations <= 3)
			self.gaborish = gaborish
			self.epfIterations = epfIterations
		}
	}

	static func writeFrameHeader(
		colorMode: ColorMode, loopFilter: LoopFilter, upsampling: Int = 1,
		writer: inout BitWriter
	) {
		let epfIterations = loopFilter.epfIterations
		writer.write(1, 0)  // not all default
		writer.write(2, 0)  // regular frame
		writer.write(1, 0)  // vardct
		if case .xyb = colorMode {
			writer.write(2, 0)  // no frame flags
		} else {
			writer.write(2, 2)  // flags selector bits (17 .. 272)
			writer.write(8, 111)  // skip adaptive dc smoothing (128)
		}

		// Non-XYB frames always write do_YCbCr; only its true branch carries
		// sampling fields.
		switch colorMode {
		case .ycbcr(let subsampling):
			writer.write(1, 1)  // alternate: YCbCr
			subsampling.write(to: &writer)
		case .rgb:
			writer.write(1, 0)  // no color transform
		case .xyb:
			break
		}

		precondition(upsampling == 1 || upsampling == 2)
		writer.write(2, upsampling == 2 ? 1 : 0)
		if case .xyb(let xQuantMatrixScale) = colorMode {
			writer.write(3, UInt64(xQuantMatrixScale))
			writer.write(3, 2)  // b_qm_scale
		}
		writer.write(2, 0)  // one pass
		writer.write(1, 0)  // no custom frame size or origin
		writer.write(2, 0)  // replace blend mode
		writer.write(1, 1)  // last frame
		writer.write(2, 0)  // no name

		if loopFilter.gaborish && epfIterations == 2 {
			writer.write(1, 1)  // default loop filter
		} else {
			writer.write(1, 0)  // not default loop filter
			writer.write(1, loopFilter.gaborish ? 1 : 0)
			if loopFilter.gaborish {
				writer.write(1, 0)  // default gaborish customization
			}
			writer.write(2, UInt64(epfIterations))
			if epfIterations > 0 {
				writer.write(1, 0)  // default epf sharpness
				writer.write(1, 0)  // default epf weights
				writer.write(1, 0)  // default epf sigma
			}
			writer.write(2, 0)  // no loop filter extensions
		}
		writer.write(2, 0)  // no frame header extensions
	}

	/// `kGlobalScaleDenom`. A transcode uses this with `quantDC = 1` so that
	/// `InvGlobalScale()` is exactly 1 and the quant field stays uniform — the
	/// JPEG's own tables carry all the quantization.
	static let jpegGlobalScale = 1 << 16

	/// Both scales use a selector plus a variable-width offset.
	static func writeQuantScales(
		globalScale: Int, quantDC: Int, writer: inout BitWriter
	) {
		if globalScale < 2049 {
			writer.write(2, 0)
			writer.write(11, UInt64(globalScale - 1))
		} else if globalScale < 4097 {
			writer.write(2, 1)
			writer.write(11, UInt64(globalScale - 2049))
		} else if globalScale < 8193 {
			writer.write(2, 2)
			writer.write(12, UInt64(globalScale - 4097))
		} else {
			writer.write(2, 3)
			writer.write(16, UInt64(globalScale - 8193))
		}

		if quantDC == 16 {
			writer.write(2, 0)
		} else if quantDC < 33 {
			writer.write(2, 1)
			writer.write(5, UInt64(quantDC - 1))
		} else if quantDC < 257 {
			writer.write(2, 2)
			writer.write(8, UInt64(quantDC - 1))
		} else {
			writer.write(2, 3)
			writer.write(16, UInt64(quantDC - 1))
		}
	}

	/// The DC global section of a streaming frame: every DC group codes its
	/// modular streams with local trees, so after the shared header fields the
	/// section carries a single `0` (no global tree) and no global code
	/// (enc_modular.cc:1290-1301).
	static func writeStreamingDCGlobal(
		params: DistanceParams, blockContextMap: JPEGBlockContextMap.Result,
		writer: inout BitWriter
	) throws {
		try writeSharedDCFields(
			dcQuantization: nil, globalScale: params.globalScale,
			quantDC: params.quantDC, blockContextMap: blockContextMap,
			writer: &writer)
		writer.write(1, 0)  // no global tree
	}

	private static func writeSharedDCFields(
		dcQuantization: [Float]?, globalScale: Int, quantDC: Int,
		blockContextMap: JPEGBlockContextMap.Result, writer: inout BitWriter
	) throws {
		if let dcQuantization {
			// `DequantMatricesEncodeDC`: the flag, then three half floats scaled
			// by 128.
			//
			// What goes on the wire is the *reciprocal* of the step. `SetDCQuant`
			// stores `1 / dc[c]` and the encoder writes that, so passing the step
			// itself overflows the half-float range as soon as the JPEG's DC
			// divisor is small — a high-quality source, exactly where it matters.
			writer.write(1, 0)  // not default dequant dc
			for channel in 0..<3 {
				try Float16Coder.write(128 / dcQuantization[channel], to: &writer)
			}
		} else {
			writer.write(1, 1)  // default dequant dc
		}
		writeQuantScales(globalScale: globalScale, quantDC: quantDC, writer: &writer)

		JPEGBlockContextMap.write(blockContextMap, writer: &writer)

		try writeColorCorrelationDC(jpegCompatible: dcQuantization != nil, writer: &writer)
	}

	static func writeDCGlobal(
		globalScale: Int,
		quantDC: Int,
		code: EntropyCode,
		modularTree: (tree: ContextTree.Prepared, code: EntropyCode),
		/// Per-channel DC quantization for a JPEG transcode, `255 * 8 / quant[0]`.
		/// Nil on the pixel path, which uses the built-in values.
		dcQuantization: [Float]? = nil,
		blockContextMap: JPEGBlockContextMap.Result,
		writer: inout BitWriter
	) throws {
		try writeSharedDCFields(
			dcQuantization: dcQuantization, globalScale: globalScale,
			quantDC: quantDC, blockContextMap: blockContextMap, writer: &writer)
		ContextTree.write(
			modularTree.tree, code: modularTree.code, writer: &writer)
		EntropyCodeWriter.write(code, writer: &writer)
	}

	/// Port of `ColorCorrelationEncodeDC` (enc_chroma_from_luma.cc). Verified
	/// against `cjxl -e 4` at the actual pinned v0.12.0 (not just a 0.13-dev
	/// checkout): at e4, the colour-correlation search
	/// `CfLHeuristics::ComputeTile` never runs (both its
	/// gates — `speed_tier <= kSquirrel` and `<= kHare` — are stricter than
	/// `kCheetah`), so the color-correlation map is exactly the default
	/// `ColorCorrelation` the frame was constructed with — pixel path
	/// (`XYB = true`) has `base_correlation_b_ = kYToBRatio = 1.0`, which
	/// passes `ColorCorrelationEncodeDC`'s all-default test and writes the
	/// single `1` bit below; a JPEG transcode's cmap (`XYB = false`,
	/// `ComputeJPEGTranscodingData`) has `base_correlation_b_ = 0`, which
	/// fails that test and writes the long form instead — every field in it
	/// still the reference's own default value (`color_factor = 84`,
	/// `base_correlation_x = 0`, `ytox_dc = ytob_dc = 0`), not a value this
	/// port invented.
	///
	/// `jpegCompatible` names this port's own transcode/pixel discriminator —
	/// it is not `ColorCorrelation::IsJPEGCompatible()` (a decoder-side check
	/// with the opposite predicate, `base_correlation_b == 0`, whose sole use
	/// is `dec_group.cc`'s JPEG-reconstruction-possibility guard); the two
	/// only coincide here because this port has no third case.
	static func writeColorCorrelationDC(jpegCompatible: Bool, writer: inout BitWriter) throws {
		if jpegCompatible {
			writer.write(1, 0)  // not default DC cmap
			writer.write(2, 0)  // colour factor: the default (84)
			try Float16Coder.write(0, to: &writer)  // base correlation X
			try Float16Coder.write(0, to: &writer)  // base correlation B
			writer.write(8, 128)  // ytox_dc = 0, offset by -128
			writer.write(8, 128)  // ytob_dc = 0
		} else {
			writer.write(1, 1)  // default DC cmap
		}
	}

	static func writeACGlobal(
		groupCount: Int, code: EntropyCode,
		/// A JPEG's quant-table stream (tokens and the global DC code). Nil on
		/// the pixel path, which signals the built-in matrices.
		quantTableStream: (tokens: [Token], code: EntropyCode)? = nil,
		coeffOrder: CoeffOrder.Result = .identity,
		/// `FramePlan.histogramSetCount`; JPEG frames are always one-shot.
		histogramSetCount: Int = 1,
		writer: inout BitWriter
	) throws {
		if let quantTableStream {
			try QuantMatrixWriter.writeCustom(
				tokens: quantTableStream.tokens, code: quantTableStream.code,
				writer: &writer)
		} else {
			writer.write(1, 1)  // all default quant matrices
		}
		precondition((1...max(groupCount, 1)).contains(histogramSetCount))
		let histogramBits = ceilLog2(groupCount)
		if histogramBits != 0 { writer.write(histogramBits, UInt64(histogramSetCount - 1)) }
		writer.write(2, coeffOrder.isCustom ? 3 : 2)  // kOrderEnc: Bits(13) or Val(0)
		CoeffOrder.write(coeffOrder, writer: &writer)
		EntropyCodeWriter.write(code, writer: &writer)
	}

	static func ceilLog2(_ n: Int) -> Int {
		n <= 1 ? 0 : (Int.bitWidth - (n - 1).leadingZeroBitCount)
	}

	/// Section sizes, so a decoder can seek to any section without parsing the
	/// ones before it.
	static func writeTOC(sections: [BitWriter], writer: inout BitWriter) {
		writer.write(1, 0)  // no permutation
		writer.zeroPadToByte()

		for section in sections {
			let size = Geometry.divCeil(section.bitsWritten, 8)
			let entry = tocEntry(size: size)
			writer.write(2, UInt64(entry.selector))
			writer.write(entry.bits, UInt64(entry.value))
		}
		writer.zeroPadToByte()
	}

	/// The TOC entry for a section of `size` bytes: a two-bit selector, then
	/// `value` in `bits` bits, counted from the selected band's offset.
	static func tocEntry(size: Int) -> (selector: Int, bits: Int, value: Int) {
		var offset = 0
		for (selector, bits) in [10, 14, 22, 30].enumerated() {
			if size < offset + (1 << bits) {
				return (selector, bits, size - offset)
			}
			offset += 1 << bits
		}
		preconditionFailure("section of \(size) bytes exceeds the largest TOC band")
	}

	/// Concatenates the sections behind their table of contents.
	///
	/// With a single AC group the format requires all four sections to be merged
	/// into one, so the TOC has a single entry.
	static func combineSections(_ sections: [BitWriter], writer: inout BitWriter) {
		var sections = sections
		if sections.count == 4 {
			var merged = sections[0]
			for i in 1..<4 { merged.append(sections[i]) }
			sections = [merged]
		}
		writeTOC(sections: sections, writer: &writer)
		writer.appendByteAligned(sections)
	}
}
