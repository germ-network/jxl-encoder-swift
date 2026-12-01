---
'@germ-network/jxl-encoder-swift': patch
---

JPEG recompression carries more embedded ICC profiles: v2 to v4 matrix/TRC profiles with parametric or sampled curves, Gray profiles, and SDR cicp profiles, on any component count. The header colour space follows the profile. Profiles with lookup tables or a PQ/HLG cicp still fall back to pixel encoding.
