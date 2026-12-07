---
'@germ-network/jxl-encoder-swift': minor
---

Remove the public `ACContext.numBlockCategories`, `ACContext.totalCount` and `ACContext.zeroDensityLimit`, and make `numCategories:` a required argument of `ACContext.zeroDensityContextsOffset(blockContext:numCategories:)` and `ACContext.nonZeroContext(nonZeros:blockContext:numCategories:)`; callers that omitted it must pass it. Encoder output bytes are unchanged.
