---
'@germ-network/jxl-encoder-swift': patch
---

`Encoder.encode` output bytes change to match libjxl: DCT8 quant matrices are computed from libjxl's quant weights, the inverse AC quantizer follows its float order, and 8-bit sRGB input is linearized with its sRGB transfer function. This removes the residual ±1 AC coefficient differences from libjxl. The public API is unchanged.
