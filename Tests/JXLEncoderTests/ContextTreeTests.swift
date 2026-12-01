import Testing

@testable import JXLEncoder

@Suite("Context tree")
struct ContextTreeTests {
	/// Clustering must produce a context map whose symbols first appear in
	/// increasing order — the format's canonical form.
	@Test("clustered context maps are canonical")
	func canonicalContextMap() {
		// Counts rise with index so fastCluster promotes later contexts first;
		// without canonical renumbering context 0 would not start at 0.
		var histograms: [Histogram] = []
		for i in 0..<12 {
			var h = Histogram()
			for _ in 0..<(50 * (i + 1)) { h.add(UInt32(i % 5)) }
			histograms.append(h)
		}
		let (clusters, contextMap) = HistogramCluster.cluster(histograms)
		#expect(clusters.count > 1)
		#expect(clusters.count <= HistogramCluster.clustersLimit)

		var seen = -1
		for entry in contextMap {
			#expect(
				Int(entry) <= seen + 1,
				"context map is not canonical: \(contextMap)")
			seen = max(seen, Int(entry))
		}
	}
}
