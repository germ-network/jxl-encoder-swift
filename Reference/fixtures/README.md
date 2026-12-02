# Color profiles

`Display-P3.icc` is the Display P3 profile distributed by the [ICC Display P3 registry](https://registry.color.org/rgb-registry/displayp3). The registry identifies Apple as the responsible organization and provides the profile. It is stored here so the test JPEG generator does not depend on a host's installed ColorSync profile.

SHA-256: `20789fdbea9835251a4f0796c8bf45cbd964896044886540da21ffc7457af0ab`

## ICC family profiles

`sRGB-v2-nano.icc`, `Rec2020-g24-v4.icc`, `sGrey-v4.icc`, `sGrey-v2-nano.icc` and `CGATS001Compat-v2-micro.icc` are from [Compact-ICC-Profiles](https://github.com/saucecontrol/Compact-ICC-Profiles) (CC0 1.0), copied from the pinned libjxl testdata checkout (`TESTDATA_COMMIT` in `libjxl.pin`) by `make_icc_family_fixtures.sh`. They stand for a v2 curve RGB, a v4 gamma RGB, a v4 parametric Gray, a v2 curve Gray, and a LUT-only CMYK scanner profile.

| File | SHA-256 |
| --- | --- |
| `sRGB-v2-nano.icc` | `72c1355ac9fa7c7e626e1faa30bd4ef89e57a3d039df249f9ca3f0aed98b3c58` |
| `Rec2020-g24-v4.icc` | `b03c9218e82ab12fc4fcac7f5a0fb10ff53ebc7ad8387ae68a6d8cf5d4dfbaa3` |
| `sGrey-v4.icc` | `00c0f94e09127520a17dc0e1d9264b5702081d96dbdb1549ee88e3631ce42a9d` |
| `sGrey-v2-nano.icc` | `ac2805b9e07b6fa3ba7406aa48e84d87041097da66220cc2a385e17bb2893cc1` |
| `CGATS001Compat-v2-micro.icc` | `73e1ba37d2bad5bab2a964f40a9eed96209666efc067c3322626214bbef234a0` |
| `libjxl-RGB_D65_SRG_Rel_SRG.icc` | `87948cdb39dc5fe2044fa8a340b09b27ad06a3a0795f6eed5b8ef4cbcf6ea051` |
| `b2a-malformed.icc` | `38c62053f35ffb8b999ad980cf7a4ccd8f884d913df90d23a914e89f7a93782a` |
| `b2a-matrix.icc` | `a48a080a721c73f0631bdb3ac4de84e4cc001549741cb4c31c46738f5a005f26` |
| `lut-2clr.icc` | `73c9758e0ecd45961bd5d51cf522b183f0c809b706b333aca26f690ef1072339` |
| `lut-gray-lab.icc` | `1f24d147aae7c8a6f0a22e64aa31f97405c846d618c8b3dd07803320e8d90bb1` |
| `lut-mAB-lab.icc` | `f827b10868730f9dd67c66b85fdc3605ff97b608c97d37f1558f24f510ebf70a` |
| `lut-mAB-xyz-noclut.icc` | `2380da8f2f90cabbe80a47179d1df047c958c1e776e9417ab7a3d4a10d14bfa1` |
| `lut-mft1-xyz.icc` | `97712ce00351e5b460c097ea4d5e3a75a39a88afe2abe3d3a2215ccb38f0a64c` |
| `lut-mft2-lab.icc` | `f71c35b9fe9a6b4b1dbe4f467cb172930a373192526297c76b22cf507513070f` |
| `lut-rgb-4in.icc` | `4b0148fbb4db0db5f9038f0e00e679144c125d4d2f7f07ae530c7e2453fd208f` |

`libjxl-RGB_D65_SRG_Rel_SRG.icc` is generated, not downloaded: pinned `cjxl in.ppm out.jxl -d 0 -x color_space=RGB_D65_SRG_Rel_SRG`, then `djxl out.jxl out.png --icc_out=<file>`. It is a v4 RGB profile with parametric curves and an SDR `cicp` tag.

The `lut-*.icc` and `b2a-*.icc` profiles are generated, not downloaded, by `make_icc_lut_profiles.py` (run by `make_icc_family_fixtures.sh`) from fixed formulas, so they are byte-for-byte reproducible. Each exercises one lookup-table layout skcms reads: `lut-mAB-lab` (A curves, 16-bit CLUT with unequal axes, M curves, matrix, B curves; Lab PCS), `lut-mAB-xyz-noclut` (M curves, matrix and B curves only; XYZ PCS), `lut-mft2-lab` (16-bit mft; Lab PCS), `lut-mft1-xyz` (8-bit mft; XYZ PCS), `lut-rgb-4in` (RGB data space with a fourth CLUT input, which skcms sets to 1, and an 8-bit CLUT), `lut-2clr` (Unknown data space, two inputs) and `lut-gray-lab` (GRAY with an A2B and no kTRC). `b2a-matrix` is an sRGB-like matrix/TRC profile with a valid B2A0 and no A2B; `b2a-malformed` is the same with a one-grid-point B2A0, which fails skcms's checks and so fails the parse.
