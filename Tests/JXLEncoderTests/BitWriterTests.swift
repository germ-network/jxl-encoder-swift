import Testing

@testable import JXLEncoder

@Suite("BitWriter")
struct BitWriterTests {
	@Test("writes least-significant-bit first within a byte")
	func lsbFirst() {
		var w = BitWriter()
		w.write(1, 1)
		w.write(1, 0)
		w.write(1, 1)
		w.zeroPadToByte()
		#expect(w.take() == [0b0000_0101])
	}

	@Test("spans byte boundaries in increasing address order")
	func acrossBytes() {
		var w = BitWriter()
		w.write(4, 0xF)
		w.write(8, 0xAB)
		w.zeroPadToByte()
		#expect(w.take() == [0xBF, 0x0A])
	}

	@Test("writes a full 56-bit word")
	func maxWidth() {
		var w = BitWriter()
		w.write(56, 0x00FF_EEDD_CCBB_AA)
		#expect(w.bitsWritten == 56)
		#expect(w.take() == [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00])
	}

	@Test("zeroPadToByte is a no-op when already aligned")
	func padAligned() {
		var w = BitWriter()
		w.write(8, 0x42)
		w.zeroPadToByte()
		#expect(w.bitsWritten == 8)
		#expect(w.take() == [0x42])
	}

	@Test(
		"a U32 field takes a matching direct value, else the fewest extra bits, first on ties"
	)
	func u32SelectorChoice() {
		func written(_ value: UInt32, _ d: [(offset: UInt32, bitCount: Int)]) -> (
			UInt8, Int
		) {
			var w = BitWriter()
			w.writeU32(value, d)
			let bits = w.bitsWritten
			w.zeroPadToByte()
			return (w.take()[0], bits)
		}
		// Direct value 3 is selector 2 with no extra bits.
		#expect(written(3, [(1, 0), (2, 0), (3, 0), (4, 0)]) == (0b10, 2))
		// A direct match beats a wider field that also holds the value.
		#expect(written(5, [(0, 3), (5, 0), (0, 0), (0, 0)]) == (0b01, 2))
		// 7 fits selectors 2 (3 bits) and 3 (2 bits): the narrower one wins.
		#expect(written(7, [(0, 0), (1, 0), (2, 3), (4, 2)]) == (0b1111, 4))
		// Selectors 0 and 1 tie at 2 extra bits: the first wins.
		#expect(written(2, [(0, 2), (1, 2), (0, 8), (1, 16)]) == (0b1000, 4))
		// The extra bits are the offset-relative value, least significant first.
		#expect(written(6, [(0, 0), (1, 0), (2, 3), (9, 8)]) == (0b1_0010, 5))
	}

	@Test("append concatenates at bit granularity")
	func appendBits() {
		var a = BitWriter()
		a.write(3, 0b101)
		var b = BitWriter()
		b.write(5, 0b11010)
		a.append(b)
		#expect(a.bitsWritten == 8)
		#expect(a.take() == [0b1101_0101])
	}

	@Test("appendByteAligned pads each section to a byte boundary")
	func appendAligned() {
		var a = BitWriter()
		a.write(8, 0x11)
		var b = BitWriter()
		b.write(4, 0x2)
		var c = BitWriter()
		c.write(8, 0x33)
		a.appendByteAligned([b, c])
		#expect(a.take() == [0x11, 0x02, 0x33])
	}
}

extension BitWriterTests {
	@Test("U64 picks libjxl's selector per range and continues varints past 4095")
	func u64EncodesSelectorsAndVarintContinuation() {
		// Bit counts follow U64Coder::CanEncode (fields.cc:523-550).
		let cases: [(value: UInt64, bits: Int)] = [
			(0, 2), (1, 6), (16, 6), (17, 10), (272, 10), (273, 15), (4095, 15),
			(4096, 24), (1 << 20 - 1, 24), (1 << 20, 33), (1 << 60 - 1, 69),
			(1 << 60, 73), (.max, 73),
		]
		for (value, bits) in cases {
			var w = BitWriter()
			w.writeU64(value)
			#expect(w.bitsWritten == bits, "\(value)")
			w.write(5, 0b10110)
			w.zeroPadToByte()
			var reader = ImageHeaderTests.HeaderBits(bytes: w.take())
			#expect(reader.u64() == value)
			#expect(reader.read(5) == 0b10110)
		}
	}
}
