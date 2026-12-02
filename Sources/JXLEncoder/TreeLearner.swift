//
//  TreeLearner.swift
//  JXLEncoder
//
//  libjxl's modular tree learning (LearnTree) as it runs at e4 for a JPEG
//  transcode's quant-table stream: Gradient predictor, default weighted-
//  predictor header, no multipliers, every pixel sampled.
//
//  Generator: lib/jxl/modular/encoding/enc_encoding.cc, enc_ma.cc
//  Upstream: libjxl@a7a9c787341cf703dede03c2009fa460cae5e5df
//  Config: -e 4 -j 1 kCheetah (tree_kind kLearn for QuantTable(0))
//
enum TreeLearner {
	/// Equal-sized channels of row-major samples.
	struct Image: Sendable {
		let width: Int
		let height: Int
		let channels: [[Int32]]
	}

	/// What the tree tests and codes at one pixel. Properties use
	/// `PredictLearn`'s edge rules (context_predict.h:525-560); the residual is
	/// against the clamped gradient, the only predictor this learner places.
	struct Pixel: Equatable, Sendable {
		let channel: Int
		/// Property 9: left + top - topLeft.
		let gradientProperty: Int64
		/// Property 15: the weighted predictor's largest-magnitude neighbour error.
		let weightedProperty: Int64
		let residual: Int32
	}

	/// The splitting properties ModularFrameEncoder selects (enc_modular.cc:549-595):
	/// the stream id is dropped below 30 streams, then the first three are kept.
	static func properties(streamCount: Int) -> [Int] {
		preconditionFailure("not implemented")
	}

	/// Visits every pixel of every channel in raster order.
	static func forEachPixel(of image: Image, _ body: (Pixel) -> Void) {
		preconditionFailure("not implemented")
	}

	/// The learned tree for one stream (LearnTree, enc_encoding.cc:209-236, 570-649).
	static func learn(
		image: Image, streamID: Int, properties: [Int]
	) -> ContextTree.Draft {
		preconditionFailure("not implemented")
	}
}
