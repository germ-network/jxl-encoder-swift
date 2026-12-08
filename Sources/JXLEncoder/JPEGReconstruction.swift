/// The facts of a parsed JPEG that its JPEG XL codestream does not carry: what
/// a decoder needs besides the coefficients, quantizers and sampling to rebuild
/// the file byte for byte. Mirrors libjxl `jpeg::JPEGData`
/// (jpeg/jpeg_data.h) less the values the frame codes; names follow libjxl.
struct JPEGReconstructionData: Equatable, Sendable {
	/// One DQT table as it appeared on the wire.
	struct QuantDefinition: Equatable, Sendable {
		/// 0 for 8-bit values, 1 for 16-bit.
		var precision: UInt8
		/// Destination slot, 0...3.
		var slot: UInt8
		/// Natural order, as in `JPEGImage.quantTables`.
		var values: [UInt16]
		/// Whether this table ends its DQT segment.
		var isLast: Bool
	}

	/// One DHT table in libjxl's stored form: the sentinel symbol 256 is added
	/// at the longest length, except for an empty DHT, which is all zeros.
	struct HuffmanCode: Equatable, Sendable {
		/// The raw Tc/Th byte: AC tables are `0x10 | n`.
		var slotID: UInt8
		/// 17 entries: `counts[i]` codes of length `i`, `counts[0] == 0`.
		var counts: [Int]
		/// Symbols in code order, ending in 256 unless the DHT was empty.
		var values: [Int]
		/// Whether this table ends its DHT segment.
		var isLast: Bool
	}

	struct ScanComponent: Equatable, Sendable {
		/// Position of the component in the frame header.
		var componentIndex: Int
		var dcTable: Int
		var acTable: Int
	}

	/// A block whose coding spent `count` ZRL symbols after its last nonzero
	/// coefficient, numbered in the scan's coding order.
	struct ExtraZeroRun: Equatable, Sendable {
		var blockIndex: Int
		var count: Int
	}

	struct Scan: Equatable, Sendable {
		var components: [ScanComponent]
		var ss: Int
		var se: Int
		var ah: Int
		var al: Int
		var extraZeroRuns: [ExtraZeroRun]
	}

	/// Every marker after SOI through EOI in file order, with 0xFF standing for
	/// each run of bytes skipped between markers.
	var markerOrder: [UInt8] = []
	/// Each APPn segment as marker byte, length bytes and payload.
	var appData: [[UInt8]] = []
	/// Each COM segment as marker byte, length bytes and payload.
	var comData: [[UInt8]] = []
	var quantDefinitions: [QuantDefinition] = []
	/// Per frame component, the position in `quantDefinitions` of the
	/// definition active when its scan began (T.81 B.2.2 requires the table
	/// installed by then), or at EOI for a component no scan selects. Of a run
	/// of identical redefinitions it names the first, as libjxl's first-match
	/// binding does.
	var componentQuantDefinitions: [Int] = []
	var huffmanCodes: [HuffmanCode] = []
	var scans: [Scan] = []
	/// The bytes of each 0xFF entry in `markerOrder`, in order.
	var interMarkerData: [[UInt8]] = []
	/// Bytes after EOI.
	var tailData: [UInt8] = []
	/// Each pad bit that completed a byte before a restart marker or at the end
	/// of a scan, most significant first, across all scans.
	var paddingBits: [Bool] = []
}

/// A JPEG's `jbrd` box payload with the metadata blobs its typed APP markers
/// leave to other boxes, as libjxl `EncodeJPEGData` produces them
/// (jpeg/enc_jpeg_data.cc).
struct JPEGReconstruction: Equatable, Sendable {
	/// libjxl `AppMarkerType`: how a decoder refills an APP segment.
	enum AppMarkerType: UInt32, Equatable, Sendable {
		case unknown = 0
		case icc = 1
		case exif = 2
		case xmp = 3
	}

	/// The Fields serialization of `JPEGData`, zero-padded to a byte, followed
	/// by one Brotli stream of the untyped APP, COM, inter-marker and tail bytes.
	let jbrd: [UInt8]
	/// Payload of the APP1 typed `exif`, after its `Exif\0\0` tag.
	let exif: [UInt8]?
	/// Payload of the first APP1 holding more than the XMP namespace tag,
	/// after the tag; the APP1 typed `xmp` can be an earlier bare tag.
	let xmp: [UInt8]?

	/// Throws when libjxl's `JPEGData` cannot express `transcode`'s source, or
	/// its typed ICC chunks have no profile coded in the codestream.
	init(_ transcode: JPEGTranscode) throws {
		let image = transcode.image
		let data = image.reconstruction
		let types = try Self.appMarkerTypes(data.appData)
		guard !types.contains(.icc) || transcode.iccProfile != nil else {
			throw JPEGReconstructionError.uncodedICC
		}
		let brotliInput = Self.brotliInput(data, types: types)
		var jbrd = try Self.fields(image, types: types)
		jbrd += BrotliEncoder.compress(brotliInput)
		self.jbrd = jbrd
		func payload(_ type: AppMarkerType, tagLength: Int) -> [UInt8]? {
			types.firstIndex(of: type).map {
				Array(data.appData[$0].dropFirst(3 + tagLength))
			}
		}
		exif = payload(.exif, tagLength: JPEGParser.exifTag.count)
		// `SetBlobsFromJpegData` (enc_jpeg_data.cc:374-408) keeps the first XMP
		// with a payload, so a bare tag the typing above claims is passed over.
		xmp = data.appData.lazy.filter { $0[0] == 0xE1 }.map { $0.dropFirst(3) }
			.first { $0.count > Self.xmpTag.count && $0.starts(with: Self.xmpTag) }
			.map { Array($0.dropFirst(Self.xmpTag.count)) }
	}

	/// `app_marker_type` for each of `appData`, by libjxl `DetectIccProfile`
	/// then `DetectBlobs`.
	static func appMarkerTypes(_ appData: [[UInt8]]) throws -> [AppMarkerType] {
		var types = [AppMarkerType](repeating: .unknown, count: appData.count)
		var typedChunks = 0
		var declaredChunks = 0
		for (position, app) in appData.enumerated() where app[0] == 0xE2 {
			// Marker byte, length bytes, tag, chunk number and chunk count.
			guard app.count >= 3 + iccTag.count + 2, app[3...].starts(with: iccTag)
			else {
				continue
			}
			let chunk = Int(app[3 + iccTag.count])
			let count = Int(app[4 + iccTag.count])
			guard chunk == typedChunks + 1 else { continue }
			if declaredChunks == 0 { declaredChunks = count }
			guard declaredChunks == count else { continue }
			typedChunks += 1
			types[position] = .icc
		}
		guard typedChunks == declaredChunks else {
			throw JPEGReconstructionError.irregularICCChunks
		}
		var haveExif = false
		var haveXMP = false
		for (position, app) in appData.enumerated() where app[0] == 0xE1 {
			let payload = app.dropFirst(3)
			if !haveExif, JPEGParser.exifPayload(payload) != nil {
				types[position] = .exif
				haveExif = true
			}
			if !haveXMP, payload.starts(with: xmpTag) {
				types[position] = .xmp
				haveXMP = true
			}
		}
		return types
	}

	private static let iccTag = Array("ICC_PROFILE\0".utf8)
	private static let xmpTag = Array("http://ns.adobe.com/xap/1.0/\0".utf8)

	/// libjxl `JPEGData::VisitFields` written by `Bundle::Write`, zero-padded to
	/// a byte.
	static func fields(_ image: JPEGImage, types: [AppMarkerType]) throws -> [UInt8] {
		let data = image.reconstruction
		precondition(types.count == data.appData.count)
		var writer = BitWriter()
		func u32(_ value: Int, _ distributions: [(offset: UInt32, bitCount: Int)]) {
			writer.writeU32(UInt32(value), distributions)
		}
		func bits(_ count: Int, _ value: Int) { writer.write(count, UInt64(value)) }
		func bool(_ value: Bool) { bits(1, value ? 1 : 0) }
		let directOneToFour: [(offset: UInt32, bitCount: Int)] = [
			(1, 0), (2, 0), (3, 0), (4, 0),
		]
		let blockCount: [(offset: UInt32, bitCount: Int)] = [
			(0, 0), (1, 2), (4, 4), (20, 16),
		]
		let blockGap: [(offset: UInt32, bitCount: Int)] = [
			(0, 0), (1, 3), (9, 5), (41, 28),
		]

		bool(image.components.count == 1)
		guard data.markerOrder.count <= 16384 else {
			throw JPEGReconstructionError.tooManyMarkers(count: data.markerOrder.count)
		}
		for marker in data.markerOrder { bits(6, Int(marker) - 0xC0) }
		for (app, type) in zip(data.appData, types) {
			u32(Int(type.rawValue), [(0, 0), (1, 0), (2, 1), (4, 2)])
			bits(16, app.count - 1)
		}
		for com in data.comData { bits(16, com.count - 1) }

		let quant = data.quantDefinitions
		guard (1...3).contains(quant.count) else {
			throw JPEGReconstructionError.quantDefinitionCount(quant.count)
		}
		u32(quant.count, directOneToFour)
		for definition in quant {
			bits(1, Int(definition.precision))
			bits(2, Int(definition.slot))
			bool(definition.isLast)
		}

		let ids = image.components.map(\.identifier)
		switch ids {
		case [1]: bits(2, 0)
		case [1, 2, 3]: bits(2, 1)
		case [0x52, 0x47, 0x42]: bits(2, 2)
		default:
			bits(2, 3)
			u32(ids.count, directOneToFour)
			for id in ids { bits(8, Int(id)) }
		}
		for definition in data.componentQuantDefinitions { bits(2, definition) }
		for position in quant.indices
		where !data.componentQuantDefinitions.contains(position) {
			guard position > 0, quant[position].values == quant[position - 1].values
			else {
				throw JPEGReconstructionError.unusedQuantDefinition(
					position: position)
			}
		}

		let codes = data.huffmanCodes
		guard (2...89).contains(codes.count) else {
			throw JPEGReconstructionError.huffmanCodeCount(codes.count)
		}
		u32(codes.count, [(4, 0), (2, 3), (10, 4), (26, 6)])
		for (position, code) in codes.enumerated() {
			bool(code.slotID >> 4 != 0)
			bits(2, Int(code.slotID & 0xF))
			bool(code.isLast)
			for count in code.counts {
				guard count <= 255 else {
					throw JPEGReconstructionError.huffmanCountOverflow(
						code: position)
				}
				u32(count, [(0, 0), (1, 0), (2, 3), (0, 8)])
			}
			for value in code.values {
				u32(value, [(0, 2), (4, 2), (8, 4), (1, 8)])
			}
		}

		for scan in data.scans {
			u32(scan.components.count, directOneToFour)
			bits(6, scan.ss)
			bits(6, scan.se)
			bits(4, scan.al)
			bits(4, scan.ah)
			for component in scan.components {
				bits(2, component.componentIndex)
				bits(2, component.acTable)
				bits(2, component.dcTable)
			}
			// last_needed_pass is always 0.
			u32(0, [(0, 0), (1, 0), (2, 0), (3, 3)])
		}
		if data.markerOrder.contains(0xDD) { bits(16, image.restartInterval) }
		for (position, scan) in data.scans.enumerated() {
			// Reset points mark back-to-back EOB runs, which need Ss > 0; sequential scans have none.
			u32(0, blockCount)
			guard scan.extraZeroRuns.count <= 65555 else {
				throw JPEGReconstructionError.tooManyExtraZeroRuns(
					scan: position, count: scan.extraZeroRuns.count)
			}
			u32(scan.extraZeroRuns.count, blockCount)
			var next = 0
			for run in scan.extraZeroRuns {
				u32(run.count, [(1, 0), (2, 2), (5, 4), (20, 8)])
				u32(run.blockIndex - next, blockGap)
				next = run.blockIndex + 1
			}
		}
		for run in data.interMarkerData {
			guard run.count <= 0xFFFF else {
				throw JPEGReconstructionError.interMarkerDataTooLong(run.count)
			}
			bits(16, run.count)
		}
		guard data.tailData.count <= 4_260_096 else {
			throw JPEGReconstructionError.tailDataTooLong(data.tailData.count)
		}
		u32(data.tailData.count, [(0, 0), (1, 8), (257, 16), (65793, 22)])
		let hasZeroPadding = data.paddingBits.contains(false)
		bool(hasZeroPadding)
		if hasZeroPadding {
			guard data.paddingBits.count < 1 << 24 else {
				throw JPEGReconstructionError.tooManyPaddingBits(
					data.paddingBits.count)
			}
			bits(24, data.paddingBits.count)
			for bit in data.paddingBits { bool(bit) }
		}
		writer.zeroPadToByte()
		return writer.take()
	}

	/// The bytes the jbrd Brotli stream compresses: untyped APP segments, then
	/// COM segments, inter-marker data and tail data.
	static func brotliInput(
		_ data: JPEGReconstructionData, types: [AppMarkerType]
	) -> [UInt8] {
		var input: [UInt8] = []
		for (app, type) in zip(data.appData, types) where type == .unknown {
			input += app
		}
		for segment in data.comData { input += segment }
		for run in data.interMarkerData { input += run }
		input += data.tailData
		return input
	}
}

/// Why libjxl's `JPEGData` cannot express a JPEG, so it has no reconstruction.
enum JPEGReconstructionError: Error, Equatable {
	/// More than 16384 markers.
	case tooManyMarkers(count: Int)
	/// Outside 1...3 DQT definitions.
	case quantDefinitionCount(Int)
	/// A definition no component uses that is first or differs from its
	/// predecessor, so a decoder cannot refill it.
	case unusedQuantDefinition(position: Int)
	/// Outside the 2...89 DHT codes the U32 field holds.
	case huffmanCodeCount(Int)
	/// 255 codes at the longest length, which the sentinel makes 256.
	case huffmanCountOverflow(code: Int)
	/// More than 65555 blocks in one scan ending in extra zero runs.
	case tooManyExtraZeroRuns(scan: Int, count: Int)
	/// An inter-marker run over 65535 bytes.
	case interMarkerDataTooLong(Int)
	/// Over 4260096 bytes after EOI.
	case tailDataTooLong(Int)
	/// More than 2^24 - 1 pad bits: reachable only with `maxCoefficientBytes`
	/// raised past its default, which bounds a file to 2^21 blocks.
	case tooManyPaddingBits(Int)
	/// ICC_PROFILE chunks that are not numbered 1...n with one declared count.
	case irregularICCChunks
	/// An APP2 typed ICC while the codestream codes no profile.
	case uncodedICC
}
