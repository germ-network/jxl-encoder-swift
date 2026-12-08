#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation
	import Testing

	@testable import JXLEncoder

	/// A manual check against a Display P3 profile the repository cannot carry
	/// (Reference/fixtures/README.md). Set `JXL_REAL_P3_ICC` to the profile and
	/// `JXL_HARNESS_PATH` to the pinned harness; CI sets neither.
	@Suite("Real Display P3 profile")
	struct RealDisplayP3Tests {
		static let path = ProcessInfo.processInfo.environment["JXL_REAL_P3_ICC"]

		@Test(
			"a JPEG carrying the real profile recompresses, and libjxl reads it as P3, D65, sRGB",
			.enabled(if: path != nil, "set JXL_REAL_P3_ICC to a Display P3 profile"))
		func realProfileRecompressesAsDisplayP3() throws {
			let profile = try [UInt8](
				Data(contentsOf: URL(fileURLWithPath: #require(Self.path))))
			let harness = try #require(
				CoeffOrderNativeIntegrationTests.harness, "set JXL_HARNESS_PATH")
			let jpeg = try Self.embed(profile, in: JPEGParserTests.fixture("small_444"))
			let image = try JPEGParser.parse(jpeg)
			#expect(image.iccProfile == profile)
			_ = try ICCProfile(validating: profile)
			#expect(Encoder.recompressJPEG(jpeg) != nil)
			let codestream = try Encoder.encodeJPEG(JPEGTranscode(image))

			let witness = try CoeffOrderNativeIntegrationTests.jpegWitness(
				sourceJPEG: Data(jpeg), codestream: Data(codestream),
				name: "real-p3")
			#expect(witness.fields["jpeg_icc.exact_bytes"] == .integers([1]))

			// The decoder's colour encoding comes from the same set_fields_from_icc
			// call jxl-icc-detect makes on the bytes the witness recovered.
			let detect = URL(fileURLWithPath: harness).deletingLastPathComponent()
				.appendingPathComponent("jxl-icc-detect")
			let process = Process()
			process.executableURL = detect
			process.arguments = ["detect", try #require(Self.path)]
			let pipe = Pipe()
			process.standardOutput = pipe
			try process.run()
			let output = pipe.fileHandleForReading.readDataToEndOfFile()
			process.waitUntilExit()
			#expect(process.terminationStatus == 0)
			let fields = try #require(
				JSONSerialization.jsonObject(with: output) as? [String: Any])
			#expect(fields["primaries"] as? Int == 11, "P3")
			#expect(fields["white_point"] as? Int == 1, "D65")
			#expect(fields["transfer_function"] as? Int == 13, "sRGB")
		}

		/// `jpeg` with `profile` in APP2 ICC_PROFILE chunks straight after SOI.
		static func embed(_ profile: [UInt8], in jpeg: [UInt8]) -> [UInt8] {
			let chunkSize = 65_519
			let count = (profile.count + chunkSize - 1) / chunkSize
			var out: [UInt8] = [0xFF, 0xD8]
			for index in 0..<count {
				let start = index * chunkSize
				let chunk = profile[start..<min(profile.count, start + chunkSize)]
				let length = 2 + 14 + chunk.count
				out += [0xFF, 0xE2, UInt8(length >> 8), UInt8(length & 0xFF)]
				out += Array("ICC_PROFILE\0".utf8)
				out += [UInt8(index + 1), UInt8(count)]
				out += chunk
			}
			return out + jpeg.dropFirst(2)
		}
	}
#endif
