import Foundation
import Testing

@testable import JXLEncoder

/// Swift's output is byte-identical to the pinned libjxl's e4 output, recorded
/// as a length and SHA-256 per case by `Reference/make_libjxl_byte_goldens.sh`.
/// Ungated, so every CI host compares against libjxl rather than against
/// Swift's own earlier output. JPEG cases compare the codestream only.
@Suite("libjxl byte goldens")
struct LibjxlByteGoldenTests {
	struct Golden: Sendable, CustomTestStringConvertible {
		var input: String
		var distance: Float?
		var inputSHA256: String
		var length: Int
		var sha256: String
		var testDescription: String {
			distance.map { "\(input) d\($0)" } ?? "\(input) jpeg"
		}
	}

	static let goldens: [Golden] = {
		guard
			let url = Bundle.module.url(
				forResource: "libjxl_e4_byte_goldens", withExtension: "tsv",
				subdirectory: "Fixtures"),
			let text = try? String(contentsOf: url, encoding: .utf8)
		else { return [] }
		return text.split(separator: "\n").filter { !$0.hasPrefix("#") }.compactMap {
			let column = $0.split(separator: "\t").map(String.init)
			guard column.count == 5, let length = Int(column[3]) else { return nil }
			return Golden(
				input: column[0], distance: Float(column[1]),
				inputSHA256: column[2],
				length: length, sha256: column[4])
		}
	}()

	@Test("the golden manifest lists every case")
	func manifestIsComplete() {
		#expect(Self.goldens.filter { $0.distance != nil }.count == 14)
		#expect(Self.goldens.filter { $0.distance == nil }.count == 11)
	}

	@Test("Swift's bytes equal libjxl's", arguments: goldens)
	func bytesMatchLibjxl(_ golden: Golden) throws {
		let input = try Self.inputBytes(golden.input)
		#expect(
			OneShotByteStabilityTests.sha256Hex(input) == golden.inputSHA256,
			"input differs from the one the golden was generated from")
		let output: [UInt8]
		if let distance = golden.distance {
			output = try Encoder.encode(
				loadPPM(data: input, name: golden.input), distance: distance)
		} else {
			output = try Encoder.encodeJPEG(JPEGTranscode(JPEGParser.parse(input)))
		}
		#expect(output.count == golden.length)
		#expect(OneShotByteStabilityTests.sha256Hex(output) == golden.sha256)
	}

	static func inputBytes(_ input: String) throws -> [UInt8] {
		if input.hasPrefix("noise:") {
			let size = input.dropFirst("noise:".count).split(separator: "x")
			return try noise(
				width: #require(Int(size[0])), height: #require(Int(size[1])))
		}
		let path = ["Fixtures"] + input.split(separator: "/").map(String.init)
		let url = try #require(
			Bundle.module.url(
				forResource: path.last, withExtension: nil,
				subdirectory: path.dropLast().joined(separator: "/")))
		return [UInt8](try Data(contentsOf: url))
	}

	/// The PPM `make_libjxl_byte_goldens.sh` writes for `noise:WxH`.
	static func noise(width: Int, height: Int) -> [UInt8] {
		var state = UInt32(truncatingIfNeeded: 0x9E37_79B9 ^ (width << 16) ^ height)
		var bytes = Array("P6\n\(width) \(height)\n255\n".utf8)
		bytes.reserveCapacity(bytes.count + width * height * 3)
		for _ in 0..<(width * height * 3) {
			state ^= state << 13
			state ^= state >> 17
			state ^= state << 5
			bytes.append(UInt8(truncatingIfNeeded: state))
		}
		return bytes
	}
}
