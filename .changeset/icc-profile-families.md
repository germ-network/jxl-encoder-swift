---
'@germ-network/jxl-encoder-swift': patch
---

JPEG recompression carries an embedded ICC profile whenever libjxl's encoder accepts it: v2 to v4 matrix/TRC profiles with parametric or sampled curves, Gray profiles, cicp profiles and profiles with A2B lookup tables (mft1, mft2, mAB), on any component count. The header colour space follows the profile. A profile libjxl detects as PQ or HLG, from a cicp tag it applies or from the profile's tone curves, still falls back to pixel encoding, as does a profile with a malformed lookup-table tag or primaries libjxl cannot store.
