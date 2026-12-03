#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation

	/// Runs an external decoder over a stream. The binary comes only from an
	/// environment variable, never from PATH, so a missing tool cannot silently
	/// skip the check.
	enum ExternalDecoder {
		static func binary(variable: String) -> String? {
			ProcessInfo.processInfo.environment[variable]
		}

		static func decode(
			_ stream: [UInt8], binary: String, arguments: (String) -> [String]
		) throws -> [UInt8] {
			let file = FileManager.default.temporaryDirectory
				.appendingPathComponent("external-decoder-\(UUID().uuidString)")
			try Data(stream).write(to: file)
			defer { try? FileManager.default.removeItem(at: file) }

			let process = Process()
			process.executableURL = URL(fileURLWithPath: binary)
			process.arguments = arguments(file.path)
			let output = Pipe()
			process.standardOutput = output
			process.standardError = FileHandle.nullDevice
			try process.run()
			let decoded = output.fileHandleForReading.readDataToEndOfFile()
			process.waitUntilExit()
			guard process.terminationStatus == 0 else {
				throw DecoderFailure(status: process.terminationStatus)
			}
			return [UInt8](decoded)
		}

		struct DecoderFailure: Error { var status: Int32 }

		static func referenceDecode(_ stream: [UInt8], binary: String) throws -> [UInt8] {
			try decode(stream, binary: binary) { ["-d", "-c", $0] }
		}

		static func peerDecode(_ stream: [UInt8], binary: String) throws -> [UInt8] {
			try decode(stream, binary: binary) { [$0] }
		}

		/// Three-channel samples in the image's colour encoding, top row first.
		struct DecodedPixels {
			struct MalformedPFM: Error {}

			var width: Int
			var height: Int
			var samples: [Float]

			/// Parses a three-channel `PF` PFM, flipping it to top-down rows.
			/// Grey `Pf` is rejected.
			init(pfm: Data) throws {
				let bytes = [UInt8](pfm)
				var offset = 0
				func token() throws -> String {
					while offset < bytes.count && bytes[offset] <= 32 {
						offset += 1
					}
					let start = offset
					while offset < bytes.count && bytes[offset] > 32 {
						offset += 1
					}
					guard start < offset else { throw MalformedPFM() }
					return String(
						decoding: bytes[start..<offset], as: UTF8.self)
				}
				guard try token() == "PF", let width = Int(try token()),
					let height = Int(try token()),
					let scale = Float(try token()),
					scale != 0
				else { throw MalformedPFM() }
				offset += 1
				let pixelCount = width * height * 3
				guard bytes.count - offset == pixelCount * MemoryLayout<Float>.size
				else {
					throw MalformedPFM()
				}
				let output = (0..<pixelCount).map { index -> Float in
					let byte = offset + index * 4
					let word =
						UInt32(bytes[byte]) | UInt32(bytes[byte + 1]) << 8
						| UInt32(bytes[byte + 2]) << 16 | UInt32(
							bytes[byte + 3]) << 24
					let bits = scale < 0 ? word : word.byteSwapped
					return Float(bitPattern: bits) * abs(scale)
				}
				var topDown = [Float](repeating: 0, count: pixelCount)
				for y in 0..<height {
					let sourceY = height - y - 1
					topDown.replaceSubrange(
						y * width * 3..<(y + 1) * width * 3,
						with: output[
							sourceY * width * 3..<(sourceY + 1) * width
								* 3])
				}
				self.width = width
				self.height = height
				self.samples = topDown
			}
		}

		/// Decodes a codestream with djxl to PFM.
		static func decodePixels(_ codestream: [UInt8], binary: String) throws
			-> DecodedPixels
		{
			let directory = FileManager.default.temporaryDirectory
				.appendingPathComponent("external-decoder-\(UUID().uuidString)")
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			defer { try? FileManager.default.removeItem(at: directory) }
			let input = directory.appendingPathComponent("input.jxl")
			let output = directory.appendingPathComponent("output.pfm")
			try Data(codestream).write(to: input)

			let process = Process()
			process.executableURL = URL(fileURLWithPath: binary)
			process.arguments = [input.path, output.path, "--quiet"]
			process.standardOutput = FileHandle.nullDevice
			try process.run()
			process.waitUntilExit()
			guard process.terminationStatus == 0 else {
				throw DecoderFailure(status: process.terminationStatus)
			}
			return try DecodedPixels(pfm: Data(contentsOf: output))
		}
	}
#endif
