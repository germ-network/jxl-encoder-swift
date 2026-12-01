---
'@germ-network/jxl-encoder-swift': minor
---

Remove the static entropy code tables (`StaticEntropyCodes`, `EntropyCode.staticDC`, and `EntropyCode.staticAC`), narrow `SectionWriter` and `ACTokenizer.writeBlockAdaptive(quantized:blockContext:numCategories:writer:)` from `public` to `internal`, and remove the `ansInfoTables:` parameter from the public `EntropyCode.init(contextMap:prefixCodes:originalContextMap:)` initializer. Encoder output bytes are unchanged.
