#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation
	import Testing

	@testable import JXLEncoder

	@Suite("Selected modular DC native integration")
	struct ModularDCNativeIntegrationTests {
		static let nativeHarnessPath = ProcessInfo.processInfo.environment[
			"JXL_HARNESS_PATH"]

		@Test(
			"independent modular payloads decode in either order with final ANS state",
			.enabled(if: nativeHarnessPath != nil))
		func modularPayloadsUseIndependentANSStates() throws {
			let fixture = try EntropyReferenceFixture.load("stream_shared_ans")
			guard
				case .integers(let contextMap)? = fixture.input.fields[
					"input.streams.context_map"],
				case .integers(let logAlpha)? = fixture.input.fields[
					"input.streams.log_alpha_size"],
				case .integers(let frequencies)? = fixture.input.fields[
					"input.streams.frequencies"],
				case .integers(let lengths)? = fixture.input.fields[
					"input.streams.lengths"],
				case .integers(let tokenValues)? = fixture.input.fields[
					"input.streams.tokens"]
			else { throw SemanticDumpError.unimplemented }
			var offset = 0
			let streams = lengths.map { length in
				(0..<Int(length)).map { _ -> Token in
					defer { offset += 2 }
					return Token(
						context: UInt32(tokenValues[offset]),
						value: UInt32(tokenValues[offset + 1]))
				}
			}
			let table = ANSInfoTable.build(
				distribution: frequencies.map(Int.init),
				alphabetSize: frequencies.count,
				logAlphaSize: Int(logAlpha[0]))
			let code = EntropyCode(
				contextMap: contextMap.map(UInt8.init), prefixCodes: [],
				ansInfoTables: [table], uintConfigurations: nil,
				logAlphabetSize: Int(logAlpha[0]))
			let dump = SwiftEntropySemanticEncoding.tokenStreams(
				tokens: streams, code: code)
			#expect(dump.differences(from: fixture.expected).isEmpty)
			let directory = FileManager.default.temporaryDirectory
				.appendingPathComponent(
					"jxl-ans-payload-witness-\(UUID().uuidString)")
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			defer { try? FileManager.default.removeItem(at: directory) }
			let inputURL = directory.appendingPathComponent("streams.sem")
			try dump.serialized.write(to: inputURL, atomically: true, encoding: .utf8)
			let process = Process()
			process.executableURL = URL(
				fileURLWithPath: try #require(Self.nativeHarnessPath))
			process.arguments = ["entropy-verify-streams", inputURL.path]
			let output = Pipe()
			let errors = Pipe()
			process.standardOutput = output
			process.standardError = errors
			try process.run()
			let data = output.fileHandleForReading.readDataToEndOfFile()
			process.waitUntilExit()
			let errorText = String(
				decoding: errors.fileHandleForReading.readDataToEndOfFile(),
				as: UTF8.self)
			guard process.terminationStatus == 0 else {
				Issue.record("independent stream decode failed: \(errorText)")
				return
			}
			let receipt = try SemanticDump(
				parsing: String(decoding: data, as: UTF8.self))
			#expect(
				receipt.fields["entropy.stream_receipt.code_is_ans"]
					== .integers([1]))
			#expect(
				receipt.fields["entropy.stream_receipt.stream_count"]
					== .integers([2]))
			#expect(
				receipt.fields["entropy.stream_receipt.order_passes"]
					== .integers([0, 1, 1, 0]))
			#expect(
				receipt.fields["entropy.stream_receipt.decoded_token_count"]
					== .integers([16]))
			guard
				case .integers(let readers)? = receipt.fields[
					"entropy.stream_receipt.readers"]
			else {
				Issue.record("missing independent decoder receipts")
				return
			}
			#expect(readers == [32, 1, 32, 1, 32, 1, 32, 1])
		}

		@Test(
			"JPEG codestream decodes and preserves source coefficient semantics",
			.enabled(if: nativeHarnessPath != nil))
		func encodedJPEGRecoversExactCoefficients() throws {
			let fixture = try JPEGParserTests.fixture("hopper_420_restart")
			let transcode = try JPEGTranscode(JPEGParser.parse(fixture))
			let codestream = try Encoder.encodeJPEG(transcode)
			let directory = FileManager.default.temporaryDirectory
				.appendingPathComponent("jxl-jpeg-witness-\(UUID().uuidString)")
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			defer { try? FileManager.default.removeItem(at: directory) }
			let sourceURL = directory.appendingPathComponent("source.jpg")
			let codestreamURL = directory.appendingPathComponent("encoded.jxl")
			try Data(fixture).write(to: sourceURL)
			try Data(codestream).write(to: codestreamURL)

			let process = Process()
			process.executableURL = URL(
				fileURLWithPath: try #require(Self.nativeHarnessPath))
			process.arguments = [
				"jpeg-witness", sourceURL.path, codestreamURL.path,
			]
			let output = Pipe()
			process.standardOutput = output
			process.standardError = FileHandle.nullDevice
			try process.run()
			let data = output.fileHandleForReading.readDataToEndOfFile()
			process.waitUntilExit()
			#expect(process.terminationStatus == 0)
			let witness = try SemanticDump(
				parsing: String(decoding: data, as: UTF8.self))
			#expect(
				witness.fields["jpeg_context.reconstructed_coefficients_exact"]
					== .integers([1]))
			let expected = try SemanticDump(
				fixture: "jpeg_hopper_420_restart_context"
			).restricted(to: ["jpeg_context"])
			#expect(witness.restricted(to: ["jpeg_context"]) == expected)
		}
	}
#endif
