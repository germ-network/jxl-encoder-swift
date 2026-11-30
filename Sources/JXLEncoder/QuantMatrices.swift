//
//  QuantMatrices.swift
//  JXLEncoder
//
//  The DCT8 quantization weights from libjxl-tiny's encoder/quant_weights.cc.
//  Only the DCT8 tables are carried over: the port is 8x8-only, so the 16x8 and
//  8x16 tables that follow them upstream are unreachable.
//
//  Generator: unrecorded
//  Upstream: libjxl-tiny (unpinned)
//  Config: OPTIMIZE_CODE=0
//

enum QuantMatrices {
	static let blockSize = 64

	/// Per-channel dequantization weights, 64 per channel in block order.
	static let weights: [Float] = [
		// channel 0
		3.1746033e-04, 3.1746057e-04, 3.1854658e-04, 3.7755401e-04, 4.4749113e-04,
		5.3038419e-04, 6.2863121e-04, 7.4507861e-04,
		3.1746057e-04, 3.1746062e-04, 3.3158599e-04, 3.8811122e-04, 4.5695182e-04,
		5.3938502e-04, 6.3753547e-04, 7.5413194e-04,
		3.1854658e-04, 3.3158599e-04, 3.6670428e-04, 4.1847790e-04, 4.8487642e-04,
		5.6626293e-04, 6.6427846e-04, 7.8140449e-04,
		3.7755401e-04, 3.8811122e-04, 4.1847790e-04, 4.6632939e-04, 5.3038419e-04,
		6.1082945e-04, 7.0903177e-04, 8.2727504e-04,
		4.4749113e-04, 4.5695182e-04, 4.8487642e-04, 5.3038419e-04, 5.9302151e-04,
		6.7320757e-04, 7.7229418e-04, 9.4286882e-04,
		5.3038419e-04, 5.3938502e-04, 5.6626293e-04, 6.1082945e-04, 6.7320757e-04,
		7.5413194e-04, 8.5507357e-04, 1.2723245e-03,
		6.2863121e-04, 6.3753547e-04, 6.6427846e-04, 7.0903177e-04, 7.7229418e-04,
		8.5507357e-04, 1.1923184e-03, 1.7919940e-03,
		7.4507861e-04, 7.5413194e-04, 7.8140449e-04, 8.2727504e-04, 9.4286882e-04,
		1.2723245e-03, 1.7919940e-03, 2.6133191e-03,
		// channel 1
		1.7857145e-03, 1.7857157e-03, 1.7904768e-03, 2.0441783e-03, 2.3338278e-03,
		2.6645192e-03, 3.0420676e-03, 3.4731133e-03,
		1.7857157e-03, 1.7857160e-03, 1.8473724e-03, 2.0886122e-03, 2.3722122e-03,
		2.6997121e-03, 3.0756146e-03, 3.5059757e-03,
		1.7904768e-03, 1.8473724e-03, 1.9982266e-03, 2.2149722e-03, 2.4845072e-03,
		2.8040458e-03, 3.1757555e-03, 3.6044519e-03,
		2.0441783e-03, 2.0886122e-03, 2.2149722e-03, 2.4100873e-03, 2.6645192e-03,
		2.9746795e-03, 3.3413812e-03, 3.7683977e-03,
		2.3338278e-03, 2.3722122e-03, 2.4845072e-03, 2.6645192e-03, 2.9068382e-03,
		3.2089923e-03, 3.5716419e-03, 3.9980840e-03,
		2.6645192e-03, 2.6997121e-03, 2.8040458e-03, 2.9746795e-03, 3.2089923e-03,
		3.5059757e-03, 3.8667743e-03, 4.2947000e-03,
		3.0420676e-03, 3.0756146e-03, 3.1757555e-03, 3.3413812e-03, 3.5716419e-03,
		3.8667743e-03, 4.2286036e-03, 4.6607289e-03,
		3.4731133e-03, 3.5059757e-03, 3.6044519e-03, 3.7683977e-03, 3.9980840e-03,
		4.2947000e-03, 4.6607289e-03, 5.1001739e-03,
		// channel 2
		1.9531252e-03, 3.4018266e-03, 5.9007513e-03, 8.3743408e-03, 1.1718751e-02,
		1.1718759e-02, 1.1968765e-02, 1.6986061e-02,
		3.4018266e-03, 4.2808522e-03, 6.4091417e-03, 8.8638803e-03, 1.1718752e-02,
		1.1718759e-02, 1.2320629e-02, 1.7413978e-02,
		5.9007513e-03, 6.4091417e-03, 7.8861341e-03, 1.0351914e-02, 1.1718754e-02,
		1.1718762e-02, 1.3408982e-02, 1.8736197e-02,
		8.3743408e-03, 8.8638803e-03, 1.0351914e-02, 1.1718752e-02, 1.1718759e-02,
		1.1718766e-02, 1.5336527e-02, 2.1072537e-02,
		1.1718751e-02, 1.1718752e-02, 1.1718754e-02, 1.1718759e-02, 1.1718764e-02,
		1.3782934e-02, 1.8288977e-02, 2.5368163e-02,
		1.1718759e-02, 1.1718759e-02, 1.1718762e-02, 1.1718766e-02, 1.3782934e-02,
		1.7413978e-02, 2.2557227e-02, 3.4232263e-02,
		1.1968765e-02, 1.2320629e-02, 1.3408982e-02, 1.5336527e-02, 1.8288977e-02,
		2.2557227e-02, 3.2079678e-02, 4.8214123e-02,
		1.6986061e-02, 1.7413978e-02, 1.8736197e-02, 2.1072537e-02, 2.5368163e-02,
		3.4232263e-02, 4.8214123e-02, 7.0312120e-02,
	]

	/// Reciprocals used when quantizing.
	///
	/// Two details are load-bearing. The reference divides in double and narrows
	/// (`1.0 / table[i]` with a double literal), and it zeroes the first entry of
	/// each channel: DC is carried by the separate DC image, so multiplying
	/// coefficient 0 by zero keeps it out of the AC stream.
	static let inverseWeights: [Float] = {
		var inv = [Float](repeating: 0, count: weights.count)
		for i in 0..<weights.count {
			inv[i] = Float(1.0 / Double(weights[i]))
		}
		for channel in 0..<3 {
			inv[channel * blockSize] = 0
		}
		return inv
	}()

	/// `GetQuantWeights` for an 8x8 transform with the default DCT distance
	/// bands: the quantization weights upstream stores as its inverse table,
	/// 64 per channel in block order, before the lowest frequency is zeroed.
	static func dct8QuantWeights() -> [Float] {
		fatalError("not yet translated")
	}

	static func inverseMatrix(channel: Int) -> ArraySlice<Float> {
		inverseWeights[channel * blockSize..<(channel + 1) * blockSize]
	}

	static func matrix(channel: Int) -> ArraySlice<Float> {
		weights[channel * blockSize..<(channel + 1) * blockSize]
	}
}
