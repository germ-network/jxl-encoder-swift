@testable import JXLEncoder

/// Byte layouts of the lookup-table tags: 'mft1', 'mft2' and 'mAB '/'mBA '.
/// Table contents follow fixed formulas so a test can say where each sample
/// of a parsed table must come from.
enum ICCLookupTableTags {
	typealias Builder = ICCProfileTests.Builder

	static func be16(_ value: Int) -> [UInt8] { [UInt8(value >> 8), UInt8(value & 0xFF)] }

	static func be32(_ value: Int) -> [UInt8] { Builder.be32(UInt32(value)) }

	/// An 'mft1' or 'mft2' tag.
	struct MFT {
		var wide = false
		var inputs = 3
		var outputs = 3
		var grid = 2
		var inputEntries = 256
		var outputEntries = 256

		var modulus: Int { wide ? 65521 : 251 }
		var width: Int { wide ? 2 : 1 }
		var gridSamples: Int {
			outputs * (0..<inputs).reduce(1) { value, _ in value * grid }
		}

		func inputValue(_ channel: Int, _ index: Int) -> Int {
			(index * index + 37 * channel + 5 * (index & 3)) % modulus
		}

		func gridValue(_ index: Int) -> Int { (index * 7 + 3) % modulus }

		func outputValue(_ channel: Int, _ index: Int) -> Int {
			(modulus - 1 - index * (channel + 2) % modulus) % modulus
		}

		var bytes: [UInt8] {
			var tag = Builder.ascii(wide ? "mft2" : "mft1") + [0, 0, 0, 0]
			tag += [UInt8(inputs), UInt8(outputs), UInt8(grid), 0]
			tag += (0..<36).map { UInt8(0x40 + $0) }
			if wide { tag += be16(inputEntries) + be16(outputEntries) }
			func sample(_ value: Int) -> [UInt8] { wide ? be16(value) : [UInt8(value)] }
			for channel in 0..<inputs {
				tag += (0..<inputEntries).flatMap {
					sample(inputValue(channel, $0))
				}
			}
			tag += (0..<gridSamples).flatMap { sample(gridValue($0)) }
			for channel in 0..<outputs {
				tag += (0..<outputEntries).flatMap {
					sample(outputValue(channel, $0))
				}
			}
			return tag
		}
	}

	/// An 'mAB ' or 'mBA ' tag: B curves, matrix, M curves, A curves and CLUT
	/// laid out in that order after the 32-byte header, each omitted when nil.
	struct MAB {
		var type = "mAB "
		var inputs = 3
		var outputs = 3
		var bCurves: [[UInt8]]? = [
			Builder.para(3, [2.4, 0.9, 0.1, 0.07, 0.04]),
			Builder.curv([0, 0x4000, 0xFFFF]),
			Builder.curv([0x0233]),
		]
		var mCurves: [[UInt8]]? = [
			Builder.curv([0, 0x2000, 0xFFFF]), Builder.para(0, [1.8]),
			Builder.curv([0, 0xC000, 0xFFFF]),
		]
		var matrix: [Double]? = [
			0.5, 0.25, -0.125, 0.75, 1, 0.0625, -0.5, 0.375, 0.875, 0.125, -0.25,
			0.0625,
		]
		var aCurves: [[UInt8]]? = [
			Builder.curv([0, 0x6000, 0xFFFF]), Builder.curv([0, 0x1000, 0xFFFF]),
			Builder.curv([0, 0x9000, 0xFFFF]),
		]
		var gridPoints = [2, 3, 2]
		var gridWidth: Int? = 2

		var modulus: Int { gridWidth == 1 ? 251 : 65521 }

		var gridSamples: Int {
			outputs * gridPoints.prefix(inputs).reduce(1, *)
		}

		/// Replaces the generated CLUT contents when set.
		var gridValues: ((Int) -> Int)?

		func gridValue(_ index: Int) -> Int {
			gridValues?(index) ?? (index * 11 + 5) % modulus
		}

		/// A table with identity curves, no matrix and the given grid: it
		/// evaluates to the CLUT's multilinear interpolation alone.
		static func clutOnly(
			inputs: Int, gridPoints: [Int], outputs: Int = 3,
			gridValues: ((Int) -> Int)? = nil
		) -> MAB {
			let identity = Builder.curv([0, 0xFFFF])
			var table = MAB(
				inputs: inputs, outputs: outputs,
				bCurves: [[UInt8]](repeating: identity, count: 3), mCurves: nil,
				matrix: nil,
				aCurves: [[UInt8]](repeating: identity, count: inputs),
				gridPoints: gridPoints)
			table.gridValues = gridValues
			return table
		}

		var bytes: [UInt8] {
			var body: [UInt8] = []
			var offsets = [0, 0, 0, 0, 0]
			func place(_ slot: Int, _ section: [UInt8]) {
				offsets[slot] = 32 + body.count
				body += section
				body += [UInt8](repeating: 0, count: (4 - body.count % 4) % 4)
			}
			func curves(_ list: [[UInt8]]) -> [UInt8] {
				list.flatMap {
					$0 + [UInt8](repeating: 0, count: (4 - $0.count % 4) % 4)
				}
			}
			if let bCurves { place(0, curves(bCurves)) }
			if let matrix {
				place(1, matrix.flatMap { Builder.fixed([$0]) })
			}
			if let mCurves { place(2, curves(mCurves)) }
			if let aCurves { place(4, curves(aCurves)) }
			if let gridWidth {
				var clut =
					gridPoints.map { UInt8($0) }
					+ [UInt8](repeating: 0, count: 16 - gridPoints.count)
				clut += [UInt8(gridWidth), 0, 0, 0]
				for index in 0..<gridSamples {
					clut +=
						gridWidth == 1
						? [UInt8(gridValue(index))] : be16(gridValue(index))
				}
				place(3, clut)
			}
			var tag =
				Builder.ascii(type) + [0, 0, 0, 0] + [
					UInt8(inputs), UInt8(outputs), 0, 0,
				]
			tag += offsets.flatMap { be32($0) }
			return tag + body
		}
	}

	/// `bytes` with consecutive big-endian 16-bit values written at `offset`.
	static func patched16(_ bytes: [UInt8], at offset: Int, _ values: [Int]) -> [UInt8] {
		var bytes = bytes
		bytes.replaceSubrange(
			offset..<offset + 2 * values.count, with: values.flatMap(be16))
		return bytes
	}

	/// `bytes` with the big-endian 32-bit value at `offset` replaced.
	static func patched(_ bytes: [UInt8], _ offset: Int, _ value: Int) -> [UInt8] {
		var bytes = bytes
		bytes.replaceSubrange(offset..<offset + 4, with: be32(value))
		return bytes
	}
}
