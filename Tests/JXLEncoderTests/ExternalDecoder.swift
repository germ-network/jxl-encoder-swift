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
			struct MalformedNPY: Error {}

			var width: Int
			var height: Int
			var samples: [Float]

			/// Parses djxl's NumPy output: version 1.0, little-endian float32,
			/// C order, shape (1, height, width, 3). Anything else is rejected.
			init(npy: Data) throws {
				let bytes = [UInt8](npy)
				let magic: [UInt8] = [0x93, 0x4E, 0x55, 0x4D, 0x50, 0x59, 1, 0]
				guard bytes.count >= 10, Array(bytes[0..<8]) == magic else {
					throw MalformedNPY()
				}
				let headerLength = Int(bytes[8]) | Int(bytes[9]) << 8
				let dataStart = 10 + headerLength
				guard bytes.count >= dataStart else { throw MalformedNPY() }
				let header = String(decoding: bytes[10..<dataStart], as: UTF8.self)
				guard header.contains("'descr': '<f4'"),
					header.contains("'fortran_order': False"),
					let open = header.range(of: "'shape': ("),
					let close = header[open.upperBound...].firstIndex(of: ")")
				else { throw MalformedNPY() }
				let shape = header[open.upperBound..<close]
					.split(separator: ",")
					.map { Int($0.trimmingCharacters(in: .whitespaces)) }
				guard shape.count == 4, shape[0] == 1, shape[3] == 3,
					let height = shape[1], let width = shape[2]
				else { throw MalformedNPY() }
				let sampleCount = width * height * 3
				guard
					bytes.count - dataStart == sampleCount
						* MemoryLayout<Float>.size
				else { throw MalformedNPY() }
				self.width = width
				self.height = height
				self.samples = (0..<sampleCount).map { index in
					let byte = dataStart + index * 4
					return Float(
						bitPattern: UInt32(bytes[byte]) | UInt32(
							bytes[byte + 1]) << 8
							| UInt32(bytes[byte + 2]) << 16
							| UInt32(bytes[byte + 3]) << 24)
				}
			}
		}

		/// Decodes a codestream with djxl to NumPy float32. djxl 0.7's PFM
		/// writer rejects 8-bit images (it packs float16, then demands 32 bits).
		static func decodePixels(_ codestream: [UInt8], binary: String) throws
			-> DecodedPixels
		{
			let directory = FileManager.default.temporaryDirectory
				.appendingPathComponent("external-decoder-\(UUID().uuidString)")
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			defer { try? FileManager.default.removeItem(at: directory) }
			let input = directory.appendingPathComponent("input.jxl")
			let output = directory.appendingPathComponent("output.npy")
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
			return try DecodedPixels(npy: Data(contentsOf: output))
		}
	}
#endif
