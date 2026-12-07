//
//  DCGroupEncoder.swift
//  JXLEncoder
//
//  Port of pixel and JPEG DC-group preparation and modular tokenization from
//  the pinned libjxl modular encoder.
//
//  A DC group carries the DC image plus the per-block control fields: the
//  chroma-from-luma maps, the AC strategy, the quant field and EPF sharpness.
//  DC uses the selected weighted predictor; metadata uses its tree-selected
//  zero, left or gradient predictor. All streams share the modular entropy code.
//

/// Per-block state a DC group encodes alongside the DC image.
public struct DCGroupData: Sendable {
	/// One plane per channel, each at its own subsampled size.
	public var quantDC: [[Int32]]
	/// Additional precision used to prepare the DC image.
	public var extraDCPrecision: UInt8 = 0
	public var rawQuantField: [UInt8]
	/// Uniform per-block EPF sharpness for the selected encoding path.
	public let epfSharpness: UInt8
	public let widthInBlocks: Int
	public let heightInBlocks: Int
	public let subsampling: ChromaSubsampling
	/// Per-channel plane dimensions, which differ from the block grid whenever
	/// chroma is subsampled.
	public let planeWidths: [Int]
	public let planeHeights: [Int]
	/// Chroma-from-luma maps, one entry per 64-pixel colour tile.
	public var ytoxMap: [Int8]
	public var ytobMap: [Int8]
	public let cmapWidth: Int
	public let cmapHeight: Int

	public init(
		widthInBlocks: Int, heightInBlocks: Int,
		subsampling: ChromaSubsampling = .none, epfSharpness: UInt8 = 4
	) {
		self.widthInBlocks = widthInBlocks
		self.heightInBlocks = heightInBlocks
		self.subsampling = subsampling
		self.epfSharpness = epfSharpness
		let widths = (0..<3).map {
			subsampling.dcPlaneSize(channel: $0, blocks: widthInBlocks, vertical: false)
		}
		let heights = (0..<3).map {
			subsampling.dcPlaneSize(channel: $0, blocks: heightInBlocks, vertical: true)
		}
		planeWidths = widths
		planeHeights = heights
		quantDC = (0..<3).map {
			[Int32](repeating: 0, count: widths[$0] * heights[$0])
		}
		rawQuantField = [UInt8](repeating: 1, count: widthInBlocks * heightInBlocks)
		cmapWidth = Geometry.divCeil(widthInBlocks * Geometry.blockDim, 64)
		cmapHeight = Geometry.divCeil(heightInBlocks * Geometry.blockDim, 64)
		ytoxMap = [Int8](repeating: 0, count: cmapWidth * cmapHeight)
		ytobMap = [Int8](repeating: 0, count: cmapWidth * cmapHeight)
	}
}

public enum DCGroupEncoder {
	static let inverseDCQuant: [Float] = [4096, 512, 256]
	static let dcQuant: [Float] = [1 / 4096, 1 / 512, 1 / 256]

	static func preparePixel(
		rawDC: [[Float]], globalScale: Int, quantDC: Int,
		data: inout DCGroupData
	) throws {
		let width = data.widthInBlocks
		let height = data.heightInBlocks
		let count = width * height
		precondition(data.subsampling.is444)
		precondition(rawDC.count == 3)
		precondition((0..<3).allSatisfy { rawDC[$0].count == count })
		data.extraDCPrecision = 1
		data.quantDC = (0..<3).map { _ in [Int32](repeating: 0, count: count) }

		let mul: Float = 2
		let scale = Float(Double(globalScale) * (1.0 / Double(1 << 16)))
		let inverseGlobalScale = Float(Double(1 << 16) / Double(globalScale))
		let dcScale = scale * Float(quantDC)
		let inverseFactors = inverseDCQuant.map { $0 * dcScale * mul }
		let inverseQuantDC = inverseGlobalScale / Float(quantDC)
		let yFactor = (inverseQuantDC * dcQuant[1]) / mul
		for channel in [1, 0, 2] {
			var predictor = DCPredictor.WeightedState(width: width)
			for y in 0..<height {
				for x in 0..<width {
					let index = y * width + x
					let left =
						x > 0
						? data.quantDC[channel][index - 1]
						: (y > 0 ? data.quantDC[channel][index - width] : 0)
					let north =
						y > 0 ? data.quantDC[channel][index - width] : left
					let northWest =
						x > 0 && y > 0
						? data.quantDC[channel][index - width - 1] : left
					let northEast =
						x + 1 < width && y > 0
						? data.quantDC[channel][index - width + 1] : north
					let northNorth =
						y > 1
						? data.quantDC[channel][index - 2 * width] : north
					let prediction = predictor.predict(
						x: x, y: y, north: north, west: left,
						northEast: northEast, northWest: northWest,
						northNorth: northNorth)

					let value: Float
					if channel == 1 {
						value =
							rawDC[channel][index]
							* inverseFactors[channel]
					} else {
						let cflFactor =
							channel == 0
							? ACGroupEncoder.xFactor
							: ACGroupEncoder.bFactor
						// Upstream's `row[x] - quant_row_y[x] * (y_factor * cfl_factor)` is FMA-contracted.
						let corrected = rawDC[channel][index].addingProduct(
							-Float(data.quantDC[1][index]),
							yFactor * cflFactor)
						value = corrected * inverseFactors[channel]
					}
					let quantized = try quantizedValue(
						scaledResidual: value - Float(prediction.guess),
						prediction: prediction.guess)
					data.quantDC[channel][index] = quantized
					predictor.updateErrors(value: quantized, x: x, y: y)
				}
			}
		}
	}

	static func quantizedValue(scaledResidual: Float, prediction: Int64) throws -> Int32 {
		guard scaledResidual.isFinite else { throw EncoderError.unsupportedDCRange }
		let deadzoned =
			scaledResidual > -0.62 && scaledResidual < 0.62
			? Float(0) : scaledResidual
		var residual = deadzoned.rounded(.toNearestOrAwayFromZero)
		if residual > 2 || residual < -2 {
			residual = (deadzoned * 0.5).rounded(.toNearestOrAwayFromZero) * 2
		}
		guard let residualValue = Int32(exactly: residual) else {
			throw EncoderError.unsupportedDCRange
		}
		let (value, overflow) = prediction.addingReportingOverflow(Int64(residualValue))
		guard !overflow, let quantizedValue = Int32(exactly: value) else {
			throw EncoderError.unsupportedDCRange
		}
		return quantizedValue
	}

	static func tokenStreams(
		data: DCGroupData, groupIndex: Int, tree: ContextTree.Prepared
	) throws -> (dc: [Token], metadata: [Token]) {
		(
			try dcTokenStream(data: data, groupIndex: groupIndex, tree: tree),
			try metadataTokenStream(
				data: data, streamID: 1 + 2 * tree.dcGroupCount + groupIndex,
				tree: tree)
		)
	}

	static func dcTokenStream(
		data: DCGroupData, groupIndex: Int, tree: ContextTree.Prepared
	) throws -> [Token] {
		var dcTokens: [Token] = []
		for (channel, storageChannel) in ACTokenizer.channelOrder.enumerated() {
			let values = data.quantDC[storageChannel]
			let width = data.planeWidths[storageChannel]
			let height = data.planeHeights[storageChannel]
			var predictor = DCPredictor.WeightedState(width: width)
			for y in 0..<height {
				for x in 0..<width {
					let index = y * width + x
					let left: Int32 =
						x > 0
						? values[index - 1]
						: (y > 0 ? values[index - width] : 0)
					let north = y > 0 ? values[index - width] : left
					let northWest =
						x > 0 && y > 0 ? values[index - width - 1] : left
					let northEast =
						x + 1 < width && y > 0
						? values[index - width + 1] : north
					let northNorth = y > 1 ? values[index - 2 * width] : north
					let prediction = predictor.predict(
						x: x, y: y, north: north, west: left,
						northEast: northEast, northWest: northWest,
						northNorth: northNorth)
					let leaf = tree.leaf(
						streamID: groupIndex + 1, channel: channel, row: y,
						north: north, west: left,
						weightedProperty: prediction.property)
					guard case .leaf(let mode, let context) = leaf,
						mode == .weighted,
						let guess = Int32(exactly: prediction.guess)
					else { throw EncoderError.unsupportedDCRange }
					let (residual, overflow) = values[index]
						.subtractingReportingOverflow(guess)
					guard !overflow else {
						throw EncoderError.unsupportedDCRange
					}
					dcTokens.append(
						Token(context: context, value: packSigned(residual))
					)
					predictor.updateErrors(value: values[index], x: x, y: y)
				}
			}
		}

		return dcTokens
	}

	static func metadataTokenStream(
		data: DCGroupData, streamID metadataStreamID: Int, tree: ContextTree.Prepared
	) throws -> [Token] {
		var metadataTokens: [Token] = []
		func appendPlane(
			values: (Int, Int) -> Int32, width: Int, height: Int, channel: Int
		) throws {
			for y in 0..<height {
				for x in 0..<width {
					let current = values(x, y)
					let left =
						x > 0
						? values(x - 1, y) : (y > 0 ? values(x, y - 1) : 0)
					let north = y > 0 ? values(x, y - 1) : left
					let northWest = x > 0 && y > 0 ? values(x - 1, y - 1) : left
					let leaf = tree.leaf(
						streamID: metadataStreamID, channel: channel,
						row: y,
						north: north, west: left, weightedProperty: 0)
					guard case .leaf(let predictor, let context) = leaf else {
						throw EncoderError.unsupportedDCRange
					}
					let guess: Int32
					switch predictor {
					case .zero: guess = 0
					case .left: guess = left
					case .gradient:
						guess = DCPredictor.clampedGradient(
							top: north, left: left, topLeft: northWest)
					case .weighted: throw EncoderError.unsupportedDCRange
					}
					let (residual, overflow) =
						current.subtractingReportingOverflow(guess)
					guard !overflow else {
						throw EncoderError.unsupportedDCRange
					}
					metadataTokens.append(
						Token(context: context, value: packSigned(residual))
					)
				}
			}
		}

		for channel in 0..<2 {
			let map = channel == 0 ? data.ytoxMap : data.ytobMap
			try appendPlane(
				values: { x, y in Int32(map[y * data.cmapWidth + x]) },
				width: data.cmapWidth, height: data.cmapHeight, channel: channel)
		}
		let blocks = data.widthInBlocks * data.heightInBlocks
		try appendPlane(
			values: { x, y in
				y == 0
					? Int32(ACTokenizer.dct8StrategyCode)
					: Int32(data.rawQuantField[x]) - 1
			},
			width: blocks, height: 2, channel: 2)
		try appendPlane(
			values: { x, y in Int32(data.epfSharpness) },
			width: data.widthInBlocks, height: data.heightInBlocks, channel: 3)
		return metadataTokens
	}

	/// One streaming DC group's two modular streams, each with its own tree,
	/// tree code and data code (libjxl groupwise, enc_modular.cc:702).
	struct LocalStreams {
		struct Stream {
			let tree: ContextTree.Prepared
			let treeCode: EntropyCode
			let code: EntropyCode
			let tokens: [Token]
		}
		let dc: Stream
		let metadata: Stream
	}

	static func localStreams(data: DCGroupData) throws -> LocalStreams {
		// Local trees never split on the stream id, so the placeholder ids below
		// are not observable.
		let trees = ContextTree.prepareLocal(group: data)
		func stream(_ tree: ContextTree.Prepared, _ tokens: [Token]) -> LocalStreams.Stream
		{
			LocalStreams.Stream(
				tree: tree,
				treeCode: SectionOptimizer.modularCode(
					tokenStreams: [tree.tokens],
					contextCount: ContextTree.treeContextCount,
					extraDCPrecision: 1, streaming: true),
				code: SectionOptimizer.modularCode(
					tokenStreams: [tokens], contextCount: tree.contextCount,
					extraDCPrecision: 1, streaming: true),
				tokens: tokens)
		}
		return LocalStreams(
			dc: stream(
				trees.dc,
				try dcTokenStream(data: data, groupIndex: 0, tree: trees.dc)),
			metadata: stream(
				trees.metadata,
				try metadataTokenStream(
					data: data, streamID: 0, tree: trees.metadata)))
	}

	/// Writes each stream with GroupHeader `use_global_tree = 0` followed by its
	/// own tree and codes.
	static func write(
		data: DCGroupData, local: LocalStreams, writer: inout BitWriter
	) throws {
		func writeStream(_ stream: LocalStreams.Stream) {
			writer.write(4, 2)  // own tree, default weighted predictor, no transforms
			EntropyCodeWriter.write(stream.treeCode, writer: &writer)
			EntropyCodeWriter.writeTokens(
				stream.tree.tokens, code: stream.treeCode, writer: &writer)
			EntropyCodeWriter.write(stream.code, writer: &writer)
			EntropyCodeWriter.writeTokens(
				stream.tokens, code: stream.code, writer: &writer)
		}
		writer.write(2, UInt64(data.extraDCPrecision))
		writeStream(local.dc)
		let blockCount = data.widthInBlocks * data.heightInBlocks
		let bitCount =
			blockCount <= 1 ? 0 : Int.bitWidth - (blockCount - 1).leadingZeroBitCount
		if bitCount != 0 { writer.write(bitCount, UInt64(blockCount - 1)) }
		writeStream(local.metadata)
	}

	static func write(
		data: DCGroupData, streams: (dc: [Token], metadata: [Token]),
		code: EntropyCode, writer: inout BitWriter
	) throws {
		writer.write(2, UInt64(data.extraDCPrecision))
		writer.write(4, 3)
		EntropyCodeWriter.writeTokens(streams.dc, code: code, writer: &writer)
		let blockCount = data.widthInBlocks * data.heightInBlocks
		let bitCount =
			blockCount <= 1 ? 0 : Int.bitWidth - (blockCount - 1).leadingZeroBitCount
		if bitCount != 0 { writer.write(bitCount, UInt64(blockCount - 1)) }
		writer.write(4, 3)
		EntropyCodeWriter.writeTokens(streams.metadata, code: code, writer: &writer)
	}
}
