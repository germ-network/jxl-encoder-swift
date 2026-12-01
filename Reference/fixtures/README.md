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

`libjxl-RGB_D65_SRG_Rel_SRG.icc` is generated, not downloaded: pinned `cjxl in.ppm out.jxl -d 0 -x color_space=RGB_D65_SRG_Rel_SRG`, then `djxl out.jxl out.png --icc_out=<file>`. It is a v4 RGB profile with parametric curves and an SDR `cicp` tag.
