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
		"an mft1 tag reads 8-bit input tables, grid and output tables and ignores its matrix (skcms.cc:737-862)",
		.disabled("not yet implemented"))
	func mft1Read() {}

	@Test(
		"an mft2 tag reads 16-bit tables of 2 to 4096 entries (skcms.cc:865-886)",
		.disabled("not yet implemented"))
	func mft2Read() {}

	@Test(
		"an mAB tag reads A curves, CLUT, M curves, matrix and B curves, scaling the matrix only for an XYZ PCS (skcms.cc:936-1059)",
		.disabled("not yet implemented"))
	func mABRead() {}

	@Test(
		"an mAB tag without a CLUT needs three inputs and skips the A stage (skcms.cc:1049-1055)",
		.disabled("not yet implemented"))
	func mABWithoutCLUTSkipsAStage() {}

	@Test(
		"every size, offset, channel-count, grid and width check of the A2B readers fails the read",
		.disabled("not yet implemented"))
	func malformedA2BTagsFail() {}

	@Test(
		"the B2A readers accept mft1, mft2 and mBA tags with skcms's checks (skcms.cc:1063-1183)",
		.disabled("not yet implemented"))
	func b2aTagsValidated() {}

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
