//
//  TreeLearner.swift
//  JXLEncoder
//
//  libjxl's modular tree learning (LearnTree) as it runs at e4 for a JPEG
//  transcode's quant-table stream: Gradient predictor, default weighted-
//  predictor header, no multipliers, every pixel sampled.
//
//  Generator: lib/jxl/modular/encoding/enc_encoding.cc, enc_ma.cc
//  Upstream: libjxl@a7a9c787341cf703dede03c2009fa460cae5e5df
//  Config: -e 4 -j 1 kCheetah (tree_kind kLearn for QuantTable(0))
//

import RealModule

enum TreeLearner {
	/// Equal-sized channels of row-major samples.
	struct Image: Sendable {
		let width: Int
		let height: Int
		let channels: [[Int32]]
	}

	/// What the tree tests and codes at one pixel. Properties use
	/// `PredictLearn`'s edge rules (context_predict.h:525-560); the residual is
	/// against the clamped gradient, the only predictor this learner places.
	struct Pixel: Equatable, Sendable {
		let channel: Int
		/// Property 9: left + top - topLeft.
		let gradientProperty: Int64
		/// Property 15: the weighted predictor's largest-magnitude neighbour error.
		let weightedProperty: Int64
		let residual: Int32
	}

	/// The splitting properties ModularFrameEncoder selects (enc_modular.cc:549-595):
	/// the stream id is dropped below 30 streams, then the first three are kept.
	static func properties(streamCount: Int) -> [Int] {
		streamCount < 30 ? [0, 15, 9] : [0, 1, 15]
	}

	/// Visits every pixel of every channel in raster order.
	static func forEachPixel(of image: Image, _ body: (Pixel) -> Void) {
		let width = image.width
		let height = image.height
		guard width > 0, height > 0 else { return }
		for (channelIndex, channel) in image.channels.enumerated() {
			precondition(channel.count == width * height)
			var wpState = DCPredictor.WeightedState(width: width)
			for y in 0..<height {
				let rowOffset = y * width
				let prevOffset = (y - 1) * width
				let prevPrevOffset = (y - 2) * width
				for x in 0..<width {
					let left =
						x > 0
						? channel[rowOffset + x - 1]
						: (y > 0 ? channel[prevOffset + x] : 0)
					let top = y > 0 ? channel[prevOffset + x] : left
					let topLeft =
						(x > 0 && y > 0)
						? channel[prevOffset + x - 1] : left
					let topRight =
						(x + 1 < width && y > 0)
						? channel[prevOffset + x + 1] : top
					let topTop = y > 1 ? channel[prevPrevOffset + x] : top

					let gradientProperty =
						Int64(left) + Int64(top) - Int64(topLeft)
					let (_, weightedProperty) = wpState.predict(
						x: x, y: y, north: top, west: left,
						northEast: topRight, northWest: topLeft,
						northNorth: topTop)
					let value = channel[rowOffset + x]
					let guess = DCPredictor.clampedGradient(
						top: top, left: left, topLeft: topLeft)
					wpState.updateErrors(value: value, x: x, y: y)
					body(
						Pixel(
							channel: channelIndex,
							gradientProperty: gradientProperty,
							weightedProperty: weightedProperty,
							residual: value - guess))
				}
			}
		}
	}

	/// The learned tree for one stream (LearnTree, enc_encoding.cc:209-236, 570-649).
	static func learn(
		image: Image, streamID: Int, properties: [Int]
	) -> ContextTree.Draft {
		let pixelCount = image.channels.reduce(0) { $0 + $1.count }
		guard pixelCount > 0 else { return .leaf(.gradient) }
		// LearnTree samples every pixel only when channel area <= 1024 (enc_encoding.cc:118-122).
		precondition(image.width * image.height <= 1024)

		let thresholds = buildThresholds(
			image: image, streamID: streamID, properties: properties)
		let uintConfig = HybridUintConfiguration(
			splitExponent: 4, msbInToken: 1, lsbInToken: 2)
		var samples: [Sample] = []
		samples.reserveCapacity(pixelCount)
		var maxToken = 0
		forEachPixel(of: image) { pixel in
			var quantized: [Int] = []
			quantized.reserveCapacity(properties.count)
			for (index, property) in properties.enumerated() {
				let raw: Int64 =
					switch property {
					case 0: Int64(pixel.channel)
					case 1: Int64(streamID)
					case 9: pixel.gradientProperty
					case 15: pixel.weightedProperty
					default:
						preconditionFailure("unsupported learner property")
					}
				quantized.append(quantize(raw, thresholds: thresholds[index]))
			}
			let encoded = uintConfig.encode(packSigned(pixel.residual))
			let token = Int(encoded.symbol)
			if token > maxToken { maxToken = token }
			samples.append(
				Sample(
					properties: quantized, token: token,
					extraBits: Int(encoded.bitCount)))
		}

		// total_pixels is initialized to pixelCount before GatherTreeData, which
		// increments it by 1 per gathered pixel (enc_encoding.cc:598-640).
		let totalPixels = pixelCount * 2
		// Match C++ float-to-double promotion before narrowing back to Float.
		// Upstream's `pixel_fraction * 0.9 + 0.1` is FMA-contracted.
		let requiredCost = Float(
			(0.1 as Double).addingProduct(
				Double(Float(samples.count) / Float(totalPixels)), 0.9))
		let threshold: Float = 159.0 * requiredCost
		let paddedSymbols = (maxToken + 1 + 3) & ~3
		return buildNode(
			samples: &samples, begin: 0, end: samples.count,
			properties: properties, thresholds: thresholds,
			threshold: threshold, paddedSymbols: paddedSymbols)
	}

	private struct Sample {
		let properties: [Int]
		let token: Int
		let extraBits: Int
	}

	private struct SplitCandidate {
		var propIndex = 0
		var val = 0
		var lcost = Float.greatestFiniteMagnitude
		var rcost = Float.greatestFiniteMagnitude
		var cost: Float { lcost + rcost }
	}

	/// `Rng` xorshift128+ (base/random.h:22-84) for `CollectPixelSamples`.
	private struct Rng {
		private var s0: UInt64 = 0x94D0_49BB_1331_11EB
		private var s1: UInt64

		init(seed: UInt64) {
			s1 = 0xBF58_476D_1CE4_E5B9 &+ seed
		}

		mutating func next() -> UInt64 {
			var x = s0
			let y = s1
			let bits = x &+ y
			s0 = y
			x ^= x << 23
			x ^= y ^ (x >> 18) ^ (y >> 5)
			s1 = x
			return bits
		}

		mutating func uniformF() -> Float {
			let bits = UInt32((next() >> 41) | 0x3F80_0000)
			return Float(bitPattern: bits) - 1.0
		}

		mutating func geometric(invLog1mp: Float) -> Int {
			let f = uniformF()
			// Single-precision logf matches std::log(float) in Rng::Geometric.
			return Int(UInt32(Float.log(1.0 - f) * invLog1mp))
		}
	}

	private static let wpPropertyThresholds: [Int32] = [
		-255, -191, -127, -95, -63, -47, -31, -23, -15, -11, -7, -5, -3, -1, 0,
		1, 3, 5, 7, 11, 15, 23, 31, 47, 63, 95, 127, 191, 255,
	]

	private static let maxPropertyValues = 32
	private static let propertyRange: Int64 = 511

	private static func quantize(_ raw: Int64, thresholds: [Int32]) -> Int {
		let clamped = Int32(min(max(raw, -propertyRange), propertyRange))
		var mapped = 0
		while mapped < thresholds.count && clamped > thresholds[mapped] {
			mapped += 1
		}
		return mapped
	}

	private static func buildThresholds(
		image: Image, streamID: Int, properties: [Int]
	) -> [[Int32]] {
		let width = image.width
		let height = image.height
		let nonEmptyChannels = image.channels.indices.filter { _ in
			width > 1 && height > 0
		}
		var channelCounts = [Int](repeating: 0, count: image.channels.count)
		for channel in nonEmptyChannels {
			channelCounts[channel] = width * height
		}
		var streamCounts = [Int](repeating: 0, count: streamID + 1)
		streamCounts[streamID] = nonEmptyChannels.count * width * height

		var diffSamples: [Int32] = []
		if !nonEmptyChannels.isEmpty {
			let nbRepeats: Float = 0.15
			// Match C++ float->double->float promotion in CollectPixelSamples.
			let fraction = Float(min(Double(nbRepeats) * 0.1, 0.99))
			let invLog1mp = Float(1.0 / Double(Float.log(1.0 - fraction)))
			var rng = Rng(seed: UInt64(streamID))
			var channelPos = 0
			var y = 0
			var x = 0
			func advance(_ amount: Int) {
				x += amount
				while x >= width {
					x -= width
					y += 1
					if y == height {
						channelPos += 1
						y = 0
						if channelPos >= nonEmptyChannels.count { return }
					}
				}
			}
			advance(rng.geometric(invLog1mp: invLog1mp))
			while channelPos < nonEmptyChannels.count {
				let channel = image.channels[nonEmptyChannels[channelPos]]
				let val = channel[y * width + x]
				let xp = x == 0 ? 1 : x - 1
				diffSamples.append(val - channel[y * width + xp])
				advance(rng.geometric(invLog1mp: invLog1mp) + 1)
			}
		}

		return properties.map { property in
			switch property {
			case 0:
				return quantizeHistogram(channelCounts, chunks: maxPropertyValues)
			case 1:
				return quantizeHistogram(streamCounts, chunks: maxPropertyValues)
			case 9:
				return quantizeSamples(diffSamples, chunks: maxPropertyValues)
			case 15:
				return wpPropertyThresholds
			default:
				preconditionFailure("unsupported learner property")
			}
		}
	}

	private static func quantizeHistogram(_ histogram: [Int], chunks: Int) -> [Int32] {
		let sum = UInt64(histogram.reduce(0, +))
		guard sum > 0, chunks > 0 else { return [] }
		var thresholds: [Int32] = []
		var cumsum: UInt64 = 0
		var threshold: UInt64 = 1
		let chunkCount = UInt64(chunks)
		for (index, count) in histogram.enumerated() {
			cumsum += UInt64(count)
			if cumsum * chunkCount >= threshold * sum {
				thresholds.append(Int32(index))
				while cumsum * chunkCount >= threshold * sum {
					threshold += 1
				}
			}
		}
		thresholds.removeLast()
		return thresholds
	}

	private static func quantizeSamples(_ samples: [Int32], chunks: Int) -> [Int32] {
		guard let rawMin = samples.min() else { return [] }
		let range: Int32 = 512
		let clampedMin = min(max(rawMin, -range), range)
		var counts = [Int](repeating: 0, count: Int(2 * range + 1))
		for sample in samples {
			let clamped = min(max(sample, -range), range)
			counts[Int(clamped - clampedMin)] += 1
		}
		return quantizeHistogram(counts, chunks: chunks).map { $0 + clampedMin }
	}

	/// 4-lane NEON summation order matching libjxl `EstimateBits` (enc_ma.cc:58-80).
	private static func estimateBits(_ counts: [Int32], symbolCount: Int) -> Float {
		let total = counts.prefix(symbolCount).reduce(0, +)
		guard total > 0 else { return 0 }
		let minProb: Float = 1.0 / 4096.0
		let invTotal: Float = 1.0 / Float(total)
		var lanes = SIMD4<Float>(repeating: 0)
		for i in 0..<symbolCount {
			let count = counts[i]
			let countF = Float(count)
			let prob = max(countF * invTotal, minProb)
			let nbps = count == total ? 0 : FastMath.log2(prob)
			lanes[i & 3] -= countF * nbps
		}
		return (lanes[0] + lanes[1]) + (lanes[2] + lanes[3])
	}

	private static func buildNode(
		samples: inout [Sample], begin: Int, end: Int,
		properties: [Int], thresholds: [[Int32]],
		threshold: Float, paddedSymbols: Int
	) -> ContextTree.Draft {
		guard begin < end else { return .leaf(.gradient) }

		var counts = [Int32](repeating: 0, count: paddedSymbols)
		var totalExtraBits = 0
		for i in begin..<end {
			counts[samples[i].token] += 1
			totalExtraBits += samples[i].extraBits
		}
		let baseBits =
			estimateBits(counts, symbolCount: paddedSymbols) + Float(totalExtraBits)
		guard baseBits > threshold else { return .leaf(.gradient) }

		var bestStaticConstant = SplitCandidate()
		var bestStatic = SplitCandidate()
		var bestNonStatic = SplitCandidate()
		var bestNoWP = SplitCandidate()

		var countsAbove = [Int32](repeating: 0, count: paddedSymbols)
		var countsBelow = [Int32](repeating: 0, count: paddedSymbols)

		for (propIndex, propID) in properties.enumerated() {
			let propSize = thresholds[propIndex].count + 1
			var usedCount = [Int](repeating: 0, count: propSize)
			var countIncrease = [Int32](repeating: 0, count: propSize * paddedSymbols)
			var extraBitsIncrease = [Int](repeating: 0, count: propSize)
			var firstUsed = propSize
			var lastUsed = 0

			for i in begin..<end {
				let p = samples[i].properties[propIndex]
				usedCount[p] += 1
				countIncrease[p * paddedSymbols + samples[i].token] += 1
				extraBitsIncrease[p] += samples[i].extraBits
				if p < firstUsed { firstUsed = p }
				if p > lastUsed { lastUsed = p }
			}
			guard firstUsed < lastUsed else { continue }

			countsAbove = counts
			for sym in 0..<paddedSymbols { countsBelow[sym] = 0 }
			var extraBitsBelow = 0

			for val in firstUsed..<lastUsed {
				guard usedCount[val] > 0 else { continue }
				extraBitsBelow += extraBitsIncrease[val]
				let baseOffset = val * paddedSymbols
				for sym in 0..<paddedSymbols {
					let delta = countIncrease[baseOffset + sym]
					countsAbove[sym] -= delta
					countsBelow[sym] += delta
				}
				let rcost =
					estimateBits(countsAbove, symbolCount: paddedSymbols)
					+ Float(totalExtraBits) - Float(extraBitsBelow)
				let lcost =
					estimateBits(countsBelow, symbolCount: paddedSymbols)
					+ Float(extraBitsBelow)
				let zeroEntropySide = rcost == 0 || lcost == 0
				let cost = lcost + rcost
				if propID < 2 {
					if zeroEntropySide {
						if cost < bestStaticConstant.cost {
							bestStaticConstant = SplitCandidate(
								propIndex: propIndex, val: val,
								lcost: lcost, rcost: rcost)
						}
					} else if cost < bestStatic.cost {
						bestStatic = SplitCandidate(
							propIndex: propIndex, val: val,
							lcost: lcost, rcost: rcost)
					}
				} else if propID == 15 {
					if cost < bestNonStatic.cost {
						bestNonStatic = SplitCandidate(
							propIndex: propIndex, val: val,
							lcost: lcost, rcost: rcost)
					}
				} else if cost < bestNoWP.cost {
					bestNoWP = SplitCandidate(
						propIndex: propIndex, val: val,
						lcost: lcost, rcost: rcost)
				}
			}
		}

		var best = bestNonStatic
		if bestNoWP.cost + threshold < baseBits && bestNoWP.cost <= best.cost {
			best = bestNoWP
		}
		if bestStatic.cost + threshold < baseBits && bestStatic.cost <= best.cost {
			best = bestStatic
		}
		if bestStaticConstant.cost + threshold < baseBits {
			best = bestStaticConstant
		}
		guard best.cost + threshold < baseBits else { return .leaf(.gradient) }

		var mid = begin
		for i in begin..<end where samples[i].properties[best.propIndex] <= best.val {
			samples.swapAt(i, mid)
			mid += 1
		}
		let greater = buildNode(
			samples: &samples, begin: mid, end: end,
			properties: properties, thresholds: thresholds,
			threshold: threshold, paddedSymbols: paddedSymbols)
		let notGreater = buildNode(
			samples: &samples, begin: begin, end: mid,
			properties: properties, thresholds: thresholds,
			threshold: threshold, paddedSymbols: paddedSymbols)
		return .split(
			property: properties[best.propIndex],
			threshold: thresholds[best.propIndex][best.val],
			greater: greater, notGreater: notGreater)
	}
}
