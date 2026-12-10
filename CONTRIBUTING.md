# Contributing

Contributions are welcomed and encouraged, within a deliberately narrow scope.

## What fits

This package reimplements one pinned libjxl configuration; the README's
[Scope](README.md#scope) defines it. Where this port and libjxl disagree, libjxl
is right and this is a bug. The gates that check this are described under
[Development](README.md#development).

So the contributions that fit are:

- **Closing gaps against the reference** — a stage not yet ported, a case it
  handles and this does not, a place the output diverges.
- **Correctness, safety and portability** — bugs, memory behaviour, keeping the
  core free of Foundation and platform frameworks (it imports only
  `RealModule` and `Synchronization`), following the pinned arm64 build's
  floating-point behaviour on every target (see
  [Determinism](README.md#determinism)).
- **Tests, tooling and documentation**, especially anything that makes a
  divergence from the reference easier to find.

What does not fit is a new coding technique, a heuristic the reference does not
have, or an optimisation that changes the bitstream. Those belong upstream in
libjxl, where they can be reviewed by the people who own the format; this
package can then follow. An improvement that leaves the bitstream identical —
speed, memory, clarity — is welcome and is not affected by any of this.

If you are unsure which side of that line a change sits on, open an issue before
writing it.


To give clarity of what is expected of our members, Germ has adopted the
code of conduct defined by the Contributor Covenant. This document is used
across many open source communities, and we think it articulates our values
well. For more, see the [Code of Conduct](./CODE_OF_CONDUCT.md)

## Reporting Bugs

Reporting bugs is a great way for anyone to help improve these libraries.
Please report them using [Github Issues](https://github.com/germ-network/jxl-encoder-swift/issues)
The open source Swift project uses GitHub Issues for tracking bugs.

Because these libraries are under very active development, we receive a lot of bug reports.
Before opening a new issue, take a moment to [browse our existing issues](https://github.com/germ-network/jxl-encoder-swift/issues) to reduce the chance of reporting a duplicate.

## Linting
The repo has a .editorconfig and .swift-format setup. We use both swift
formatter and linter:
```
swift format . -ri && swift format lint . -r
```

## Static Analyzer
We also use the [periphery static analyzer](https://github.com/peripheryapp/periphery) and have a configured `periphery.yml`


## Changesets
We use [Changesets](https://github.com/changesets/changesets) to document changes and releases.
Please [generate a changeset](https://github.com/changesets/changesets/blob/main/docs/adding-a-changeset.md) for your pull requests.