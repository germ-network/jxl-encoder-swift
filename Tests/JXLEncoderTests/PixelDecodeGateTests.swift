#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation
	import Testing

	@testable import JXLEncoder

	/// djxl decodes Swift pixel codestreams. The binary comes only from
	/// DJXL_REFERENCE; with it set, a missing binary or failed decode fails.
	@Suite("Pixel decode gates")
	struct PixelDecodeGateTests {
		static var decoder: String? { ExternalDecoder.binary(variable: "DJXL_REFERENCE") }

		@Test(
			"djxl decodes the level 10 container a side over 2^18 produces",
			.enabled(if: decoder != nil))
		func level10ContainerDecodesWithDjxl() throws {
			let decoder = try #require(Self.decoder)
			let width = (1 << 18) + 1
			let source = try JXLContainerTests.level10Image.get()
			let bytes = try JXLContainerTests.level10Encoding.get()
			#expect(bytes.starts(with: JXLSignature.container))
			let decoded = try ExternalDecoder.decodePixels(bytes, binary: decoder)
			try #require(decoded.width == width && decoded.height == 8)
			try #require(decoded.samples.count == source.samples.count)
			var total = 0.0
			for (expected, actual) in zip(source.samples, decoded.samples) {
				total += abs(Double(expected) - Double(actual) * 255)
			}
			// MAE on 0-255 is 10.89 on arm64 with pinned djxl. Signalling the quant
			// field one step off (it still decodes) gives 13.02.
			let mae = total / Double(source.samples.count)
			print("level10ContainerDecodesWithDjxl: MAE \(mae)")
			#expect(mae < 12, "MAE \(mae) against the source")
		}

		@Test(.enabled(if: decoder != nil))
		func extremeFiniteCodestreamsDecodeWithFiniteSamples() async throws {
			let decoder = try #require(Self.decoder)
			let width = 9
			let height = 7
			var rgb = [UInt8](repeating: 0, count: width * height * 3)
			var grayRGB = rgb
			for pixel in 0..<(width * height) {
				let value = UInt8((pixel * 37) % 256)
				grayRGB.replaceSubrange(
					pixel * 3..<(pixel + 1) * 3, with: [value, value, value])
				for channel in 0..<3 {
					rgb[pixel * 3 + channel] = UInt8(
						(pixel * (channel * 11 + 7)) % 256)
				}
			}
			let images = [
				try ImageBuffer(width: width, height: height, samples: rgb),
				try ImageBuffer(width: width, height: height, samples: grayRGB),
			]
			let boundary = Float(bitPattern: 0x4760_70FC)
			for distance in [boundary, Float.greatestFiniteMagnitude] {
				for image in images {
					let bytes = try Encoder.encode(image, distance: distance)
					let decoded = try ExternalDecoder.decodePixels(
						bytes, binary: decoder)
					#expect(decoded.width == width)
					#expect(decoded.height == height)
					#expect(decoded.samples.count == width * height * 3)
					#expect(decoded.samples.allSatisfy { $0.isFinite })
				}
			}
		}

		@Test(
			"decoded odd RGB and gray keep dimensions and channel meaning",
			.enabled(if: decoder != nil))
		func decodedOddRGBAndGrayKeepOutputDimensionsAndMeaning() async throws {
			let decoder = try #require(Self.decoder)
			let width = 1025
			let height = 257
			let seamX = 512
			for gray in [false, true] {
				let channels = 3
				var samples = [UInt8](
					repeating: 0, count: width * height * channels)
				for y in 0..<height {
					for x in 0..<width {
						let offset = (y * width + x) * channels
						if gray {
							let value = UInt8(
								(x + y) * 255 / (width + height - 2)
							)
							samples[offset] = value
							samples[offset + 1] = value
							samples[offset + 2] = value
						} else {
							samples[offset] = UInt8(
								x * 255 / (width - 1))
							samples[offset + 1] = UInt8(
								y * 255 / (height - 1))
							samples[offset + 2] = UInt8(
								(x + y) * 255 / (width + height - 2)
							)
						}
					}
				}
				let image = try ImageBuffer(
					width: width, height: height, samples: samples,
					channels: channels)
				for concurrent in [false, true] {
					let encoded =
						concurrent
						? try await Encoder.encodeConcurrently(
							image, distance: 10)
						: try Encoder.encode(image, distance: 10)
					let decoded = try ExternalDecoder.decodePixels(
						encoded, binary: decoder)
					#expect(decoded.width == width && decoded.height == height)
					#expect(decoded.samples.count == width * height * 3)
					for channel in 0..<3 {
						let values = stride(
							from: channel, to: decoded.samples.count,
							by: 3
						)
						.map { Int(decoded.samples[$0] * 100) }
						#expect(Set(values).count > 20)
					}
					if !gray {
						func sample(_ x: Int, _ y: Int, _ channel: Int)
							-> Float
						{
							decoded.samples[
								(y * width + x) * 3 + channel]
						}
						#expect(
							sample(768, 128, 0) - sample(256, 128, 0)
								> 0.3)
						#expect(
							abs(
								sample(768, 128, 1)
									- sample(256, 128, 1))
								< 0.08)
						#expect(
							sample(768, 128, 2) - sample(256, 128, 2)
								> 0.15)
						#expect(
							sample(512, 192, 1) - sample(512, 64, 1)
								> 0.3)
						#expect(
							abs(
								sample(512, 192, 0)
									- sample(512, 64, 0)) < 0.08
						)
						#expect(
							sample(512, 192, 2) - sample(512, 64, 2)
								> 0.05)
					}
					if gray {
						var maxChannelDifference: Float = 0
						for pixel in 0..<(width * height) {
							let i = pixel * 3
							maxChannelDifference = max(
								maxChannelDifference,
								max(
									abs(
										decoded.samples[i]
											- decoded
											.samples[
												i
													+ 1
											]),
									abs(
										decoded.samples[i]
											- decoded
											.samples[
												i
													+ 2
											])))
						}
						#expect(maxChannelDifference < 0.02)
					}
					var maxSeamStep: Float = 0
					var maxNeighborStep: Float = 0
					for y in 2..<(height - 2) {
						for channel in 0..<3 {
							func sample(_ x: Int) -> Float {
								decoded.samples[
									(y * width + x) * 3
										+ channel]
							}
							maxSeamStep = max(
								maxSeamStep,
								abs(
									sample(seamX)
										- sample(seamX - 1))
							)
							for x in (seamX - 5)..<(seamX - 1) {
								maxNeighborStep = max(
									maxNeighborStep,
									abs(
										sample(x + 1)
											- sample(x))
								)
							}
							for x in (seamX + 1)..<(seamX + 5) {
								maxNeighborStep = max(
									maxNeighborStep,
									abs(
										sample(x + 1)
											- sample(x))
								)
							}
						}
					}
					#expect(maxSeamStep <= maxNeighborStep * 3 + 0.01)
				}
			}
		}

		@Test(
			"encoded multi-group pixels decode with meaningful reconstruction and clean seams",
			.enabled(if: decoder != nil))
		func encodedPixelDCDecodesAcrossGroups() throws {
			let size = 600
			var source = [UInt8](repeating: 0, count: size * size * 3)
			for y in 0..<size {
				for x in 0..<size {
					let i = (y * size + x) * 3
					source[i] = UInt8(x * 255 / (size - 1))
					source[i + 1] = UInt8(y * 255 / (size - 1))
					source[i + 2] = UInt8((x + y) * 255 / (2 * (size - 1)))
				}
			}
			let encoded = try Encoder.encode(
				ImageBuffer(width: size, height: size, samples: source),
				distance: 1.0)
			let decoded = try ExternalDecoder.decodePixels(
				encoded, binary: try #require(Self.decoder))
			#expect(decoded.width == size && decoded.height == size)
			#expect(decoded.samples.count == size * size * 3)
			for channel in 0..<3 {
				let values = stride(from: channel, to: decoded.samples.count, by: 3)
					.map { Int(decoded.samples[$0] * 1000) }
				#expect(Set(values).count > 128)
			}
			func meanError(_ xRange: Range<Int>) -> Double {
				var total = 0
				for y in 0..<size {
					for x in xRange {
						let i = (y * size + x) * 3
						for channel in 0..<3 {
							let expected =
								Double(source[i + channel]) / 255
							let actual = Double(
								decoded.samples[i + channel])
							total += Int(abs(expected - actual) * 255)
						}
					}
				}
				return Double(total) / Double(size * xRange.count * 3)
			}
			let overall = meanError(0..<size)
			#expect(overall < 12)
			for boundary in [256, 512] {
				#expect(
					meanError((boundary - 8)..<(boundary + 8)) < overall * 2 + 4
				)
			}
		}

		@Test(
			"default-order pixel codestream decodes natively",
			.enabled(if: decoder != nil))
		func defaultOrderPixelCodestreamDecodes() throws {
			let width = 32
			let height = 32
			var pixels = [UInt8](repeating: 0, count: width * height * 3)
			for y in 0..<height {
				for x in 0..<width {
					let index = (y * width + x) * 3
					pixels[index] = UInt8(x * 255 / (width - 1))
					pixels[index + 1] = UInt8(y * 255 / (height - 1))
					pixels[index + 2] = UInt8(
						(x + y) * 255 / (width + height - 2))
				}
			}
			let counts = [CoeffOrder.ZeroCounts](
				repeating: CoeffOrder.ZeroCounts(), count: 3)
			#expect(
				!CoeffOrder.compute(
					counts: counts, widthInBlocks: 4, heightInBlocks: 4
				).isCustom)
			let decoded = try ExternalDecoder.decodePixels(
				Encoder.encode(
					ImageBuffer(width: width, height: height, samples: pixels),
					distance: 1.0),
				binary: try #require(Self.decoder))
			#expect(decoded.samples.count * MemoryLayout<Float>.size > 32 * 32 * 3)
		}

		@Test("NumPy parsing keeps shape, byte order and row order")
		func npyParsing() throws {
			let values: [Float] = [1, 2, 3, 4, 5, 6]
			func npy(
				descr: String = "<f4", shape: String = "1, 2, 1, 3", count: Int = 6
			) -> Data {
				let header =
					"{'descr': '\(descr)', 'fortran_order': False, 'shape': (\(shape)), }\n"
				var data = Data([0x93, 0x4E, 0x55, 0x4D, 0x50, 0x59, 1, 0])
				data.append(contentsOf: [
					UInt8(header.utf8.count % 256),
					UInt8(header.utf8.count / 256),
				])
				data.append(contentsOf: header.utf8)
				for value in values.prefix(count) {
					withUnsafeBytes(of: value.bitPattern.littleEndian) {
						data.append(contentsOf: $0)
					}
				}
				return data
			}
			let decoded = try ExternalDecoder.DecodedPixels(npy: npy())
			#expect(decoded.width == 1)
			#expect(decoded.height == 2)
			#expect(decoded.samples == values)
			for malformed in [
				npy(descr: ">f4"), npy(shape: "1, 2, 1, 1"),
				npy(shape: "2, 1, 1, 3"),
				npy(count: 5), npy() + Data([0]),
			] {
				#expect(throws: ExternalDecoder.DecodedPixels.MalformedNPY.self) {
					try ExternalDecoder.DecodedPixels(npy: malformed)
				}
			}
		}

		struct PlacementCase: Sendable, CustomTestStringConvertible {
			var width: Int
			var height: Int
			var distance: Float
			var expectsStreaming: Bool
			var testDescription: String {
				"\(width)x\(height) d\(distance) \(expectsStreaming ? "streaming" : "one-shot")"
			}
		}

		static let placementCases: [PlacementCase] =
			[1, 3].flatMap { distance in
				[
					PlacementCase(
						width: 1, height: 1, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 7, height: 9, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 255, height: 257, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 257, height: 255, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 2048, height: 256, distance: distance,
						expectsStreaming: false),
					PlacementCase(
						width: 2304, height: 256, distance: distance,
						expectsStreaming: true),
					PlacementCase(
						width: 768, height: 768, distance: distance,
						expectsStreaming: true),
					PlacementCase(
						width: 2057, height: 257, distance: distance,
						expectsStreaming: true),
				]
			}

		/// Every 256-px group carries its own high-frequency texture, so a group
		/// decoded with another group's AC shows up as one group's error far above
		/// the rest. With at least three full groups, each full group's MAE must stay
		/// under 2x the lower median full-group MAE + 4 on 0-255: the constants of
		/// the seam bound in `encodedPixelDCDecodesAcrossGroups`, with the median group
		/// in place of the overall MAE. It detects fewer than half the full groups
		/// being misplaced. The median full-group MAE must also stay under an
		/// absolute cap, so a uniformly wrong reconstruction fails too: measured
		/// medians are 2.04 (d1) and 4.98 (d3); signalling the quant field one step
		/// off gives 4.46 and 6.80. Smaller frames check dimensions and finiteness
		/// only.
		@Test(.enabled(if: decoder != nil), arguments: placementCases)
		func groupPlacement(_ placement: PlacementCase) throws {
			let decoder = try #require(Self.decoder)
			let (width, height) = (placement.width, placement.height)
			let image = try Self.makePlacementImage(width: width, height: height)
			let streams: Bool
			if case .streaming = FramePlan(
				dim: ImageDim(width: width, height: height), upsampling: 1)
			{
				streams = true
			} else {
				streams = false
			}
			try #require(streams == placement.expectsStreaming)
			let decoded = try ExternalDecoder.decodePixels(
				Encoder.encode(image, distance: placement.distance), binary: decoder
			)
			#expect(decoded.width == width)
			#expect(decoded.height == height)
			#expect(decoded.samples.count == width * height * 3)
			#expect(decoded.samples.allSatisfy { $0.isFinite })

			let group = Geometry.groupDim
			let fullGroups = (0..<(height / group)).flatMap { gy in
				(0..<(width / group)).map { gx in (gx: gx, gy: gy) }
			}
			guard fullGroups.count >= 3 else { return }

			let decodedValues = decoded.samples.map { Double($0) * 255 }
			let sourceValues = image.samples.map { Double($0) }
			func meanAbsoluteError(
				_ left: [Double], group leftGroup: (gx: Int, gy: Int),
				_ right: [Double], group rightGroup: (gx: Int, gy: Int)
			) -> Double {
				var total = 0.0
				for y in 0..<group {
					for x in 0..<group {
						let leftIndex =
							((leftGroup.gy * group + y) * width
								+ leftGroup.gx * group + x) * 3
						let rightIndex =
							((rightGroup.gy * group + y) * width
								+ rightGroup.gx * group + x) * 3
						for channel in 0..<3 {
							total += abs(
								left[leftIndex + channel]
									- right[
										rightIndex + channel
									])
						}
					}
				}
				return total / Double(group * group * 3)
			}

			let errors = fullGroups.map {
				meanAbsoluteError(decodedValues, group: $0, sourceValues, group: $0)
			}
			let median = errors.sorted()[(errors.count - 1) / 2]
			let medianCap: Double = placement.distance == 1 ? 3 : 6
			#expect(median < medianCap, "median group MAE \(median)")
			let bound = 2 * median + 4

			var separation = Double.infinity
			for (index, first) in fullGroups.enumerated() {
				for second in fullGroups[(index + 1)...] {
					separation = min(
						separation,
						meanAbsoluteError(
							sourceValues, group: first, sourceValues,
							group: second))
				}
			}
			print(
				"groupPlacement \(placement.testDescription): median MAE \(median), "
					+ "bound \(bound), worst group MAE \(errors.max() ?? 0), "
					+ "min source separation \(separation)")
			try #require(
				separation > bound,
				"groups are not distinguishable at this bound: redesign the input")
			#expect(
				errors.allSatisfy { $0 < bound },
				"a full group's MAE \(errors.max() ?? 0) reaches the bound \(bound)"
			)
		}

		/// A base shared by every group (a function of x % 256, y % 256) plus a
		/// zero-mean 2-4 px texture seeded by the group index, so groups differ
		/// in AC while their coding error stays comparable.
		static func makePlacementImage(width: Int, height: Int) throws -> ImageBuffer {
			let group = Geometry.groupDim
			let groupsAcross = Geometry.divCeil(width, group)
			let baseAmplitude = 50.0
			let textureAmplitude = 45.0
			let periods = [2.0, 3.0, 4.0]
			var samples = [UInt8](repeating: 0, count: width * height * 3)
			for y in 0..<height {
				for x in 0..<width {
					let index = (y / group) * groupsAcross + x / group
					let seed = (index &+ 1) &* 2_654_435_761
					let periodX = periods[seed % 3]
					let periodY = periods[(seed / 3) % 3]
					let phase = Double((seed / 9) % 64) / 64 * 2 * Double.pi
					let texture =
						textureAmplitude
						* sin(
							2 * Double.pi
								* (Double(x) / periodX + Double(y)
									/ periodY)
								+ phase)
					let u = 2 * Double.pi * Double(x % group) / Double(group)
					let v = 2 * Double.pi * Double(y % group) / Double(group)
					let base = [sin(u), sin(v), sin(u + v)]
					for channel in 0..<3 {
						let value =
							128 + baseAmplitude * base[channel]
							+ texture
						samples[(y * width + x) * 3 + channel] = UInt8(
							value.rounded())
					}
				}
			}
			return try ImageBuffer(width: width, height: height, samples: samples)
		}
	}
#endif
