![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# Tiny Tapeout Verilog Project Template

- [Read the documentation for project](docs/info.md)

## What is Tiny Tapeout?

Tiny Tapeout is an educational project that aims to make it easier and cheaper than ever to get your digital and analog designs manufactured on a real chip.

To learn more and get started, visit https://tinytapeout.com.

## Set up your Verilog project

1. Add your Verilog files to the `src` folder.
2. Edit the [info.yaml](info.yaml) and update information about your project, paying special attention to the `source_files` and `top_module` properties. If you are upgrading an existing Tiny Tapeout project, check out our [online info.yaml migration tool](https://tinytapeout.github.io/tt-yaml-upgrade-tool/).
3. Edit [docs/info.md](docs/info.md) and add a description of your project.
4. Adapt the testbench to your design. See [test/README.md](test/README.md) for more information.

The GitHub action will automatically build the ASIC files using [LibreLane](https://www.zerotoasiccourse.com/terminology/librelane/).

## Enable GitHub actions to build the results page

- [Enabling GitHub Pages](https://tinytapeout.com/faq/#my-github-action-is-failing-on-the-pages-part)

## Resources

- [FAQ](https://tinytapeout.com/faq/)
- [Digital design lessons](https://tinytapeout.com/digital_design/)
- [Learn how semiconductors work](https://tinytapeout.com/siliwiz/)
- [Join the community](https://tinytapeout.com/discord)
- [Build your design locally](https://www.tinytapeout.com/guides/local-hardening/)

## What next?

- [Submit your design to the next shuttle](https://app.tinytapeout.com/).
- Edit [this README](README.md) and explain your design, how it works, and how to test it.
- Share your project on your social network of choice:
  - LinkedIn [#tinytapeout](https://www.linkedin.com/search/results/content/?keywords=%23tinytapeout) [@TinyTapeout](https://www.linkedin.com/company/100708654/)
  - Mastodon [#tinytapeout](https://chaos.social/tags/tinytapeout) [@matthewvenn](https://chaos.social/@matthewvenn)
  - X (formerly Twitter) [#tinytapeout](https://twitter.com/hashtag/tinytapeout) [@tinytapeout](https://twitter.com/tinytapeout)
  - Bluesky [@tinytapeout.com](https://bsky.app/profile/tinytapeout.com)

# Parameterised mesh NoC for Tiny Tapeout (GF180)
 
An XY-routed mesh network-on-chip in one 1x1 Tiny Tapeout tile on GF180MCU, with two 4-bit off-chip links (4-phase req/ack handshake) and an on-chip node per router.
 
- [Project documentation: how it works and how to test it](docs/info.md)
- [Testbench and parameter sweeps](test/README.md)
 
## Build configuration
 
The mesh is set by parameters in `src/project.v`. The taped-out build is:
 
| Parameter | Value | Meaning |
|---|---|---|
| `MESH_X` x `MESH_Y` | 3 x 1 | three routers in a row |
| `ADDR_W` | 3 | 16-bit flits; up to 6 routers |
| `FIFO_DEPTH` | 1 | 1-flit buffer per router input |
| `SPAD0_DEPTH` | 4 | bytes of scratchpad at node 0 |
| `NODE_SPAD` | 0 | other nodes are echo-only |
 
This hardened at about 71% utilisation of the tile. A 2x2 mesh does not fit in a GF180 1x1 tile.
 
The defaults in `test/Makefile` must match `src/project.v`, because the gate-level test runs on a netlist built from the `project.v` defaults.
 
## Source files
 
| File | Contents |
|---|---|
| `src/project.v` | top level (`tt_um_khkhiu_noc`): pins, links, mesh, nodes |
| `src/noc_mesh.v` | builds the `MESH_X` x `MESH_Y` grid and wires neighbours together |
| `src/noc_router.v` | 5-port XY router with round-robin output arbiters |
| `src/noc_fifo.v` | router input buffer |
| `src/noc_node.v` | on-chip endpoint: scratchpad and echo |
| `src/noc_link.v` | off-chip link receiver and transmitter (4-phase, nibble-serial) |
