//
//  QuantMatrixWriter.swift
//  JXLEncoder
//
//  Transmits a JPEG's own quantization tables, which a transcode must carry
//  because the coefficients were quantized with them. The pixel path always
//  signals the built-in tables; the format is `DequantMatricesEncode`
//  (lib/jxl/enc_quant_weights.cc) and `EncodeQuantTable` (lib/jxl/enc_modular.cc).
//
//  The table does not ride as a plain array. `kQuantModeRAW` sends a half-float
//  denominator and then an 8x8x3 image through the modular sub-bitstream, so
//  this reuses the tree and entropy machinery the DC groups already use.
//

enum QuantMatrixWriter {
	/// Quant table slots the format defines. All but the first are signalled as
	/// library defaults; only DCT8 carries the JPEG's table.
	static let tableCount = 17
	/// `kLog2NumQuantModes`.
	static let modeBits = 3
	static let modeLibrary: UInt64 = 0
	/// Last of the eight modes: Library, ID, DCT2, DCT4, DCT4X8, AFV, DCT, RAW.
	/// Counting them off a grep is how this first came out as 6, which the
	/// decoder rejects as "Invalid mode".
	static let modeRAW: UInt64 = 7

	/// `qtable_den` for an unshifted RAW table. The decoder rebuilds each weight
	/// as `1 / (den * qtable[i])`, so this is what turns a JPEG divisor back into
	/// the 255 x 8 scale JXL works in.
	static let denominator: Float = 1.0 / (8 * 255)

	/// The QuantTable(0) stream's tokens against the frame's global tree, for the
	/// global histograms (enc_modular.cc:1269-1277, 1300-1321).
	static func tokens(tables: [[UInt16]], tree: ContextTree.Prepared) -> [Token] {
		let streamID = 1 + 3 * tree.dcGroupCount
		let image = TreeLearner.Image(
			width: 8, height: 8,
			channels: tables.map { $0.map(Int32.init) })
		var tokens: [Token] = []
		tokens.reserveCapacity(3 * 64)
		TreeLearner.forEachPixel(of: image) { pixel in
			// Stream 1+3n only traverses {0, 1, 9, 15} splits, so row/north/west are unread.
			let leaf = tree.leaf(
				streamID: streamID, channel: pixel.channel,
				row: 0, north: 0, west: 0,
				weightedProperty: pixel.weightedProperty,
				gradientProperty: pixel.gradientProperty)
			guard case .leaf(let predictor, let context) = leaf else {
				preconditionFailure("expected leaf from global tree")
			}
			precondition(predictor == .gradient)
			tokens.append(
				Token(context: context, value: packSigned(pixel.residual)))
		}
		return tokens
	}

	/// Writes the quant matrices for a JPEG transcode.
	///
	/// Every slot has to be written once anything is non-default — the format has
	/// no way to say "table 0 only" — so the other sixteen go out as library
	/// entries. Those cost three bits each: the predefined index is written in
	/// zero bits, there being only one predefined table.
	static func writeCustom(
		tokens: [Token], code: EntropyCode, writer: inout BitWriter
	) throws {
		writer.write(1, 0)  // not all default

		// Slot 0 is DCT8, the only strategy this encoder emits.
		writer.write(modeBits, modeRAW)
		try Float16Coder.write(denominator, to: &writer)
		// GroupHeader: use_global_tree = 1, wp_default = 1, nb_transforms = 0.
		writer.write(4, 3)
		EntropyCodeWriter.writeTokens(tokens, code: code, writer: &writer)

		for _ in 1..<tableCount {
			writer.write(modeBits, modeLibrary)
		}
	}
}
