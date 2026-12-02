import Testing

@testable import JXLEncoder

/// The curves, lookup tables and source transform skcms evaluates for a profile
/// give the values skcms_Transform gives, bit for bit.
@Suite("ICC transform")
struct ICCTransformTests {
	@Test(
		"a curve read from a tag sequence reports its size rounded up to 4 bytes (skcms.cc:888-913)"
	)
	func readReportsPaddedSize() throws {
		typealias Builder = ICCProfileTests.Builder
		let cases: [(tag: [UInt8], size: Int)] = [
			(Builder.curv([]), 12),
			(Builder.curv([0x0100]), 16),
			(Builder.curv([0, 1, 2]), 20),
			(Builder.curv([0, 1, 2, 3]), 20),
			(Builder.para(0, [2.2]), 16),
			(Builder.para(3, [2.4, 0.9, 0.1, 0.07, 0.04]), 32),
		]
		for (tag, size) in cases {
			let padded = tag + [UInt8](repeating: 0xFF, count: 40)
			#expect(try ICCCurve.read(padded[...]).size == size)
		}

		let two = Builder.curv([0, 1, 2]) + [0, 0] + Builder.para(0, [2])
		let first = try ICCCurve.read(two[...])
		#expect(first.size == 20)
		#expect(try ICCCurve.read(two[first.size...]).curve.g == 2)

		#expect(throws: ICCProfile.Rejection.truncatedSampledCurve) {
			try ICCCurve.read(Builder.curv([0, 1, 2]).dropLast()[...])
		}
		#expect(throws: ICCProfile.Rejection.unsupportedCurveType) {
			try ICCCurve.read([0x70, 0x61][...])
		}
	}

	@Test(
		"an 8-bit table entry is scaled by 1/255 and a 16-bit entry by 1/65535 (Transform_inl.h:596-606)"
	)
	func tableEntriesScaleByWidth() throws {
		typealias Builder = ICCProfileTests.Builder
		let entries: [UInt16] = [0, 1, 255, 257, 261, 0x1234, 0x8000, 0xFFFE, 0xFFFF]
		let curve = try ICCCurve(Builder.curv(entries)[...])
		#expect(curve.table == entries.map { Float($0) * (1 / 65535) })
		#expect(curve.table != entries.map { Float($0) / 65535 })
	}

	@Test(
		"a table within 1/(2N) of the identity line canonicalizes to the identity curve (skcms.cc:1240-1254)"
	)
	func identityTableCanonicalized() throws {
		typealias Builder = ICCProfileTests.Builder
		let identity = ICCCurve(table: [])
		for entries in [
			[0, 0xFFFF], [0, 0x8000, 0xFFFF], [0, 0xA000, 0xFFFF],
			(0..<256).map { UInt16(($0 * 0xFFFF + 127) / 255) },
		] as [[UInt16]] {
			let curve = try ICCCurve(Builder.curv(entries)[...])
			#expect(curve.canonicalized() == identity)
			#expect(curve.canonicalized()(0.3) == 0.3)
		}
		#expect(identity.canonicalized() == identity)
	}

	@Test(
		"a table just outside the identity tolerance stays a table")
	func nearIdentityTableKept() throws {
		typealias Builder = ICCProfileTests.Builder
		for entries in [
			[0, 0xAE14, 0xFFFF],
			[0, 0x8000, 0xFFFE],
			[0x0200, 0x8000, 0xFFFF],
			[0, 0x2000, 0x8000, 0xFFFF],
		] as [[UInt16]] {
			let curve = try ICCCurve(Builder.curv(entries)[...])
			#expect(curve.canonicalized() == curve)
		}
	}

	@Test(
		"parametric and power curves mirror negative inputs; tables clamp them (Transform_inl.h:301-319, 617-639)"
	)
	func negativeInputsMirrorOrClamp() throws {
		typealias Builder = ICCProfileTests.Builder
		let parametric = try ICCCurve(Builder.para(3, [2.4, 0.9, 0.1, 0.07, 0.04])[...])
		let gamma = try ICCCurve(Builder.para(0, [2.2])[...])
		for curve in [parametric, gamma] {
			for x: Float in [0.01, 0.2, 0.5, 1, 3] {
				#expect(curve(-x).bitPattern == (-curve(x)).bitPattern)
			}
			#expect(curve(-0.0).sign == .minus)
		}

		let table = try ICCCurve(Builder.curv([0x1000, 0x8000, 0xF000])[...])
		#expect(table(-1) == table(0))
		#expect(table(2) == table(1))
		#expect(table(0) == Float(0x1000) * (1 / 65535))
		#expect(table(1) == Float(0xF000) * (1 / 65535))
	}

	@Test(
		"a one-entry curv of gamma 0 takes apply_tf, not apply_gamma (skcms.cc:2484-2487)")
	func zeroGammaTakesTransferFunction() throws {
		typealias Builder = ICCProfileTests.Builder
		let curve = try ICCCurve(Builder.curv([0])[...])
		#expect(curve.g == 0)
		#expect(curve(0) == 0)
		#expect(curve(1) == 1)
		for x: Float in [0.25, 0.5, 0.75] {
			#expect(abs(curve(x) - 1) < 1e-6)
			#expect(curve(-x).bitPattern == (-curve(x)).bitPattern)
		}
		let identity = try ICCCurve(Builder.curv([])[...])
		#expect(identity(0.5) == 0.5)
	}

	@Test(
		"an mft1 tag reads 8-bit input tables, grid and output tables and ignores its matrix (skcms.cc:737-862)"
	)
	func mft1Read() throws {
		typealias Tags = ICCLookupTableTags
		for (inputs, grid) in [(3, 2), (4, 3), (1, 5)] {
			let mft = Tags.MFT(inputs: inputs, grid: grid)
			for pcsIsLab in [false, true] {
				let tag = mft.bytes + [0, 0, 0]
				let table = try #require(
					ICCLookupTable(a2b: tag[...], pcsIsLab: pcsIsLab))
				#expect(
					table.inputCurves
						== (0..<inputs).map { channel in
							ICCCurve(
								table: (0..<256).map {
									Float(
										mft.inputValue(
											channel, $0)
									) * (1 / 255)
								}
							).canonicalized()
						})
				#expect(table.inputCurves.allSatisfy { !$0.table.isEmpty })
				#expect(table.gridPoints == [Int](repeating: grid, count: inputs))
				#expect(
					table.grid
						== (0..<mft.gridSamples).map {
							Float(mft.gridValue($0)) * (1 / 255)
						})
				#expect(
					table.outputCurves
						== (0..<3).map { channel in
							ICCCurve(
								table: (0..<256).map {
									Float(
										mft.outputValue(
											channel, $0)
									) * (1 / 255)
								}
							).canonicalized()
						})
				#expect(table.matrixCurves.isEmpty)
				#expect(table.matrix.isEmpty)
				#expect(table.pcsIsLab == pcsIsLab)
			}
		}
	}

	@Test(
		"an mft2 tag reads 16-bit tables of 2 to 4096 entries (skcms.cc:865-886)")
	func mft2Read() throws {
		typealias Tags = ICCLookupTableTags
		for mft in [
			Tags.MFT(wide: true, inputs: 4, grid: 3, inputEntries: 5, outputEntries: 7),
			Tags.MFT(
				wide: true, inputs: 1, grid: 2, inputEntries: 4096, outputEntries: 2
			),
		] {
			let table = try #require(
				ICCLookupTable(a2b: mft.bytes[...], pcsIsLab: true))
			#expect(
				table.inputCurves
					== (0..<mft.inputs).map { channel in
						ICCCurve(
							table: (0..<mft.inputEntries).map {
								Float(mft.inputValue(channel, $0))
									* (1 / 65535)
							}
						).canonicalized()
					})
			#expect(table.gridPoints == [Int](repeating: mft.grid, count: mft.inputs))
			#expect(
				table.grid
					== (0..<mft.gridSamples).map {
						Float(mft.gridValue($0)) * (1 / 65535)
					})
			#expect(
				table.outputCurves
					== (0..<3).map { channel in
						ICCCurve(
							table: (0..<mft.outputEntries).map {
								Float(mft.outputValue(channel, $0))
									* (1 / 65535)
							}
						).canonicalized()
					})
		}

		let identity = Tags.MFT(wide: true, inputEntries: 2, outputEntries: 2)
		let table = try #require(
			ICCLookupTable(
				a2b: Tags.patched16(identity.bytes, at: 52, [0, 0xFFFF])[...],
				pcsIsLab: false))
		#expect(table.inputCurves[0] == ICCCurve(table: []))
		#expect(!table.inputCurves[1].table.isEmpty)
		let identityOutput = Tags.patched16(identity.bytes, at: 112, [0, 0xFFFF])
		let outputTable = try #require(
			ICCLookupTable(a2b: identityOutput[...], pcsIsLab: false))
		#expect(outputTable.outputCurves[0] == ICCCurve(table: []))
		#expect(!outputTable.outputCurves[1].table.isEmpty)

		for bad in [
			Tags.MFT(wide: true, inputEntries: 1),
			Tags.MFT(wide: true, inputEntries: 4097),
			Tags.MFT(wide: true, outputEntries: 1),
			Tags.MFT(wide: true, outputEntries: 4097),
		] {
			#expect(ICCLookupTable(a2b: bad.bytes[...], pcsIsLab: false) == nil)
		}
	}

	@Test(
		"an mAB tag reads A curves, CLUT, M curves, matrix and B curves, scaling the matrix only for an XYZ PCS (skcms.cc:936-1059)"
	)
	func mABRead() throws {
		typealias Tags = ICCLookupTableTags
		func curves(_ tags: [[UInt8]]?) throws -> [ICCCurve] {
			try (tags ?? []).map { try ICCCurve($0[...]).canonicalized() }
		}
		for (pcsIsLab, width) in [(false, 2), (true, 2), (false, 1)] {
			let mab = Tags.MAB(gridWidth: width)
			let table = try #require(
				ICCLookupTable(a2b: mab.bytes[...], pcsIsLab: pcsIsLab))
			#expect(table.inputCurves == (try curves(mab.aCurves)))
			#expect(table.matrixCurves == (try curves(mab.mCurves)))
			#expect(table.outputCurves == (try curves(mab.bCurves)))
			#expect(table.gridPoints == [2, 3, 2])
			let scale: Float = width == 1 ? 1 / 255 : 1 / 65535
			#expect(table.grid == (0..<36).map { Float(mab.gridValue($0)) * scale })
			let factor: Float = pcsIsLab ? 1 : 65535 / 32768
			let values = try #require(mab.matrix).map { Float($0) }
			#expect(
				table.matrix
					== (0..<3).map { row in
						[
							factor * values[3 * row],
							factor * values[3 * row + 1],
							factor * values[3 * row + 2],
							factor * values[9 + row],
						]
					})
			#expect(table.pcsIsLab == pcsIsLab)
		}

		let identity = Tags.Builder.curv([0, 0xFFFF])
		var withIdentities = Tags.MAB()
		withIdentities.bCurves![1] = identity
		withIdentities.mCurves![2] = identity
		let canonical = try #require(
			ICCLookupTable(a2b: withIdentities.bytes[...], pcsIsLab: false))
		#expect(canonical.outputCurves[1] == ICCCurve(table: []))
		#expect(canonical.matrixCurves[2] == ICCCurve(table: []))
		#expect(
			!canonical.outputCurves[0].table.isEmpty || canonical.outputCurves[0].g != 1
		)

		let bare = Tags.MAB(mCurves: nil, matrix: nil)
		let bareTable = try #require(ICCLookupTable(a2b: bare.bytes[...], pcsIsLab: false))
		#expect(bareTable.matrixCurves.isEmpty && bareTable.matrix.isEmpty)
		#expect(bareTable.inputCurves.count == 3)

		for inputs in [1, 4] {
			let mab = Tags.MAB(
				inputs: inputs,
				aCurves: Array(Tags.MAB().aCurves!.prefix(1))
					+ [[UInt8]](
						repeating: Tags.Builder.curv([0, 0x1000, 0xFFFF]),
						count: inputs - 1),
				gridPoints: [5, 2, 3, 2])
			let table = try #require(
				ICCLookupTable(a2b: mab.bytes[...], pcsIsLab: false))
			#expect(table.inputCurves.count == inputs)
			#expect(table.gridPoints == Array([5, 2, 3, 2].prefix(inputs)))
			#expect(
				table.grid
					== (0..<mab.gridSamples).map {
						Float(mab.gridValue($0)) * (1 / 65535)
					})
		}
	}

	@Test(
		"an mAB tag without a CLUT needs three inputs and skips the A stage (skcms.cc:1049-1055)"
	)
	func mABWithoutCLUTSkipsAStage() throws {
		typealias Tags = ICCLookupTableTags
		let skipped = Tags.MAB(aCurves: nil, gridWidth: nil)
		let table = try #require(ICCLookupTable(a2b: skipped.bytes[...], pcsIsLab: false))
		#expect(table.inputCurves.isEmpty && table.gridPoints.isEmpty && table.grid.isEmpty)
		#expect(table.outputCurves.count == 3 && table.matrixCurves.count == 3)

		let zeroInputs = Tags.MAB(inputs: 0, aCurves: [], gridPoints: [])
		let zero = try #require(ICCLookupTable(a2b: zeroInputs.bytes[...], pcsIsLab: false))
		#expect(zero.inputCurves.isEmpty && zero.gridPoints.isEmpty && zero.grid.isEmpty)

		for inputs in [0, 1, 2, 4] {
			#expect(
				ICCLookupTable(
					a2b: Tags.MAB(inputs: inputs, aCurves: nil, gridWidth: nil)
						.bytes[...],
					pcsIsLab: false) == nil)
		}
	}

	@Test(
		"every size, offset, channel-count, grid and width check of the A2B readers fails the read"
	)
	func malformedA2BTagsFail() throws {
		typealias Tags = ICCLookupTableTags
		let mft1 = Tags.MFT().bytes
		let mft2 = Tags.MFT(wide: true, inputEntries: 4, outputEntries: 4).bytes
		let mab = Tags.MAB()
		let size = mab.bytes.count
		func patched(_ bytes: [UInt8], _ offset: Int, _ value: UInt8) -> [UInt8] {
			var bytes = bytes
			bytes[offset] = value
			return bytes
		}
		let truncatedCurve =
			Tags.Builder.ascii("curv") + [0, 0, 0, 0] + Tags.be32(10) + [0, 1]
		let zeroSlope = Tags.Builder.para(1, [2.4, 0, 0.1])
		let cases: [(String, [UInt8])] = [
			("mft1 shorter than its header", Array(mft1.prefix(47))),
			("mft2 shorter than its header", Array(mft2.prefix(51))),
			("mft1 without input channels", patched(mft1, 8, 0)),
			("mft1 with five input channels", patched(mft1, 8, 5)),
			("mft1 with two output channels", patched(mft1, 9, 2)),
			("mft1 with four output channels", patched(mft1, 9, 4)),
			("mft1 with one grid point", patched(mft1, 10, 1)),
			("mft1 with no grid points", patched(mft1, 10, 0)),
			("mft1 one byte short", Array(mft1.dropLast())),
			("mft2 one byte short", Array(mft2.dropLast())),
			(
				"mft2 with input table of one entry",
				Tags.MFT(wide: true, inputEntries: 1).bytes
			),
			(
				"mft2 with input table of 4097",
				Tags.MFT(wide: true, inputEntries: 4097).bytes
			),
			(
				"mft2 with output table of one entry",
				Tags.MFT(wide: true, outputEntries: 1).bytes
			),
			(
				"mft2 with output table of 4097",
				Tags.MFT(wide: true, outputEntries: 4097).bytes
			),
			("mAB shorter than its header", Array(mab.bytes.prefix(31))),
			("mAB with two outputs", patched(mab.bytes, 9, 2)),
			("mAB with four outputs", patched(mab.bytes, 9, 4)),
			("mAB with five inputs", patched(mab.bytes, 8, 5)),
			("mAB without B curves", Tags.MAB(bCurves: nil).bytes),
			("mAB with M curves and no matrix", Tags.MAB(matrix: nil).bytes),
			("mAB with a matrix and no M curves", Tags.MAB(mCurves: nil).bytes),
			("mAB with A curves and no CLUT", Tags.MAB(gridWidth: nil).bytes),
			("mAB with a CLUT and no A curves", Tags.MAB(aCurves: nil).bytes),
			("mAB with CLUT width 3", Tags.MAB(gridWidth: 3).bytes),
			("mAB with a one-point grid axis", Tags.MAB(gridPoints: [2, 1, 2]).bytes),
			("mAB with a zero-point grid axis", Tags.MAB(gridPoints: [0, 3, 2]).bytes),
			(
				"mAB with a CLUT header past the end",
				Tags.patched(mab.bytes, 24, size - 19)
			),
			("mAB with a CLUT one byte short", Array(mab.bytes.dropLast())),
			(
				"mAB with a one-byte CLUT one byte short",
				Array(Tags.MAB(gridWidth: 1).bytes.dropLast())
			),
			(
				"mAB with an M curve that is not a curve",
				Tags.patched(mab.bytes, 20, 100)
			),
			(
				"mAB with an A curve that is not a curve",
				Tags.patched(mab.bytes, 28, 100)
			),
			(
				"mAB with a matrix one byte short",
				Tags.patched(mab.bytes, 16, size - 47)
			),
			("mAB with a B curve offset at the end", Tags.patched(mab.bytes, 12, size)),
			(
				"mAB with a B curve offset past the end",
				Tags.patched(mab.bytes, 12, size + 4)
			),
			(
				"mAB with a B curve that is not a curve",
				Tags.patched(mab.bytes, 12, 32 + 60)
			),
			(
				"mAB with a truncated last B curve",
				Tags.MAB(
					bCurves: [
						mab.bCurves![0], mab.bCurves![1], truncatedCurve,
					], mCurves: nil,
					matrix: nil, aCurves: nil, gridWidth: nil
				).bytes
			),
			(
				"mAB with a B curve skcms rejects",
				Tags.MAB(
					bCurves: [mab.bCurves![0], mab.bCurves![1], zeroSlope],
					mCurves: nil,
					matrix: nil, aCurves: nil, gridWidth: nil
				).bytes
			),
			(
				"mAB with four inputs and no CLUT",
				Tags.MAB(inputs: 4, aCurves: nil, gridWidth: nil).bytes
			),
			("an mBA tag", Tags.MAB(type: "mBA ").bytes),
			("a tag of another type", patched(mab.bytes, 0, 0x63)),
		]
		for (name, bytes) in cases {
			#expect(ICCLookupTable(a2b: bytes[...], pcsIsLab: false) == nil, "\(name)")
		}

		#expect(
			ICCLookupTable(
				a2b: Tags.patched(mab.bytes, 16, size - 48)[...], pcsIsLab: false)
				!= nil)
	}

	@Test(
		"the B2A readers accept mft1, mft2 and mBA tags with skcms's checks (skcms.cc:1063-1183)"
	)
	func b2aTagsValidated() throws {
		typealias Tags = ICCLookupTableTags
		func mba(outputs: Int = 3, aCurves: Int? = nil, gridWidth: Int? = nil) -> [UInt8] {
			let curve = Tags.Builder.curv([0, 0x6000, 0xFFFF])
			return Tags.MAB(
				type: "mBA ", outputs: outputs,
				aCurves: aCurves.map { [[UInt8]](repeating: curve, count: $0) },
				gridWidth: gridWidth
			).bytes
		}
		let valid: [(String, [UInt8])] = [
			("mft1 with three outputs", Tags.MFT().bytes),
			("mft1 with four outputs", Tags.MFT(outputs: 4).bytes),
			(
				"mft2 with four outputs",
				Tags.MFT(wide: true, outputs: 4, inputEntries: 4).bytes
			),
			("mBA with a CLUT", mba(aCurves: 3, gridWidth: 2)),
			("mBA with a four-output CLUT", mba(outputs: 4, aCurves: 4, gridWidth: 1)),
			("mBA without a CLUT", mba()),
		]
		for (name, bytes) in valid {
			#expect(ICCLookupTable.isValid(b2a: bytes[...]), "\(name)")
		}
		let size = mba(aCurves: 3, gridWidth: 2).count
		let invalid: [(String, [UInt8])] = [
			("mft1 with four inputs", Tags.MFT(inputs: 4).bytes),
			("mft1 with two outputs", Tags.MFT(outputs: 2).bytes),
			("mft1 with five outputs", Tags.MFT(outputs: 5).bytes),
			("mft1 with one grid point", Tags.MFT(grid: 1).bytes),
			(
				"mft2 one byte short",
				Array(Tags.MFT(wide: true, inputEntries: 4).bytes.dropLast())
			),
			("an mAB tag", Tags.MAB().bytes),
			("mBA with four outputs and no CLUT", mba(outputs: 4)),
			(
				"mBA with a four-output CLUT one byte short",
				Array(mba(outputs: 4, aCurves: 4, gridWidth: 1).dropLast())
			),
			(
				"mBA with four outputs and three A curves",
				mba(outputs: 4, aCurves: 3, gridWidth: 2)
			),
			("mBA with five outputs", mba(outputs: 5, aCurves: 5, gridWidth: 2)),
			(
				"mBA with a matrix past the end",
				Tags.patched(mba(aCurves: 3, gridWidth: 2), 16, size - 47)
			),
		]
		for (name, bytes) in invalid {
			#expect(!ICCLookupTable.isValid(b2a: bytes[...]), "\(name)")
		}
		#expect(
			ICCLookupTable(
				a2b: Tags.MFT(wide: true, inputs: 3, outputs: 3).bytes[...],
				pcsIsLab: false) != nil)
	}

	@Test(
		"the CLUT varies its last input fastest and weights corners in skcms's order (Transform_inl.h:685-770)",
		.disabled("not yet implemented"))
	func clutInterpolatesInSkcmsOrder() {}

	@Test(
		"one- and two-input CLUTs, as Unknown data spaces carry, interpolate like skcms",
		.disabled("not yet implemented"))
	func fewerInputCLUTsInterpolate() {}

	@Test(
		"a Lab connection space converts the table output to XYZ (Transform_inl.h:1143-1162)",
		.disabled("not yet implemented"))
	func labConnectionSpaceConvertedToXYZ() {}

	@Test(
		"a CMYK source samples inverted inputs with K = 0; another four-input source samples K = 1 (skcms.cc:2819-2828)",
		.disabled("not yet implemented"))
	func fourthChannelFollowsDataSpace() {}

	@Test(
		"unit and interior inputs through every committed LUT profile match skcms_Transform without FP contraction, bit for bit",
		.disabled("not yet implemented"))
	func matchesSkcmsGoldens() {}
}
