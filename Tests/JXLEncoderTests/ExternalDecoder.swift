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
				.appendingPathComponent("brotli-\(UUID().uuidString).br")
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
			var width: Int
			var height: Int
			var samples: [Float]
		}

		/// Decodes a codestream with djxl to PFM.
		static func djxlPixels(_ codestream: [UInt8], binary: String) throws
			-> DecodedPixels
		{
			fatalError("contract: implemented in build")
		}

		/// Parses a three-channel PFM, flipping it to top-down rows.
		static func readPFM(_ data: Data) throws -> DecodedPixels {
			fatalError("contract: implemented in build")
		}
	}
#endif
