---
'@germ-network/jxl-encoder-swift': patch
---

JPEG recompression carries more embedded ICC profiles: v2 to v4 matrix/TRC profiles with parametric or sampled curves, Gray profiles, SDR cicp profiles and profiles with A2B lookup tables (mft1, mft2, mAB), on any component count. The header colour space follows the profile. A profile with a malformed lookup-table tag or a PQ/HLG cicp still falls back to pixel encoding.
