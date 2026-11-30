#if (os(macOS) && !targetEnvironment(macCatalyst)) || os(Linux)
	import Foundation
	import Testing

	@testable import JXLEncoder

	/// The jbrd fields against pinned libjxl `EncodeJPEGData` through the
	/// `jpeg-jbrd-fields` harness command at `JXL_HARNESS_PATH`.
	@Suite("JPEG reconstruction native integration")
	struct JPEGReconstructionNativeTests {
		@Test(
			"fields equal libjxl's for every portable JPEG fixture both sides express",
			.enabled(if: CoeffOrderNativeIntegrationTests.harness != nil))
		func fieldsMatchLibjxl() throws {
			var compared = 0
			let fixtures = try Self.portableJPEGs()
			for (name, path) in fixtures {
				let data = try Array(Data(contentsOf: URL(fileURLWithPath: path)))
				let image = try JPEGParser.parse(data)
				let types = try JPEGReconstruction.appMarkerTypes(
					image.reconstruction.appData)
				let swift = try JPEGReconstruction.fields(image, types: types)
				guard let libjxl = try Self.libjxlFields(path: path) else {
					continue
				}
				#expect(swift == libjxl, "\(name)")
				compared += 1
			}
			// The one file libjxl refuses is the D-2 divergence.
			#expect(compared == fixtures.count - 1)
		}

		@Test(
			"libjxl refuses exactly the fixtures whose T.81 binding leaves a differing definition unused",
			.enabled(if: CoeffOrderNativeIntegrationTests.harness != nil))
		func libjxlRefusalsAreActiveBindingDivergences() throws {
			let refused = try Self.portableJPEGs().filter {
				try Self.libjxlFields(path: $0.path) == nil
			}.map(\.name)
			#expect(refused == ["scan_420_111_dqt_redefined"])
		}

		/// Every portable `.jpg` fixture except the `reject_*` files, by name.
		static func portableJPEGs() throws -> [(name: String, path: String)] {
			let root = PackageCheckout.root.appendingPathComponent(
				"Tests/JXLEncoderTests/Fixtures")
			let walker = try #require(FileManager.default.enumerator(atPath: root.path))
			return (walker.allObjects as! [String])
				.filter { $0.hasSuffix(".jpg") }
				.map {
					(
						name: String($0.dropLast(4)),
						path: root.appendingPathComponent($0).path
					)
				}
				.filter { !$0.name.hasPrefix("reject_") }
				.sorted { $0.name < $1.name }
		}

		/// The Fields prefix libjxl writes for the file, or nil when it refuses.
		static func libjxlFields(path: String) throws -> [UInt8]? {
			let harness = try #require(CoeffOrderNativeIntegrationTests.harness)
			let process = Process()
			process.executableURL = URL(fileURLWithPath: harness)
			process.arguments = ["jpeg-jbrd-fields", path]
			let output = Pipe()
			process.standardOutput = output
			process.standardError = FileHandle.nullDevice
			try process.run()
			let data = output.fileHandleForReading.readDataToEndOfFile()
			process.waitUntilExit()
			guard process.terminationStatus == 0 else { return nil }
			let hex = String(decoding: data, as: UTF8.self).trimmingCharacters(
				in: .whitespacesAndNewlines)
			return stride(from: 0, to: hex.count, by: 2).map {
				let start = hex.index(hex.startIndex, offsetBy: $0)
				return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!
			}
		}
	}
#endif
