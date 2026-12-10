# Testbench

cocotb tests for the NoC. Python plays the off-chip side of both links, using the same 4-phase handshake as the real board, with random delays on every step.

| Test | Checks |
|---|---|
| `test_pins` | output enables and idle levels after reset |
| `test_echo_every_node` | both links ping every node and get the right reply |
| `test_scratchpad` | write, then read back, node 0's scratchpad |
| `test_ext_to_ext` | links A and B send to each other at the same time |
| `test_stress` | random traffic from both links at once; nothing lost, duplicated or reordered per source |

## How to run

RTL simulation with the taped-out configuration:

```sh
make -B
```

Any other mesh configuration:

```sh
make -B MESH_X=2 MESH_Y=2 ADDR_W=3 FIFO_DEPTH=2 SPAD0_DEPTH=8 NODE_SPAD=0
```

`ADDR_W` must satisfy `MESH_X * MESH_Y + 2 <= 2**ADDR_W`.

Gate-level simulation (run by the GDS action; locally, copy the hardened netlist to `gate_level_netlist.v` first):

```sh
make -B GATES=yes
```

The defaults at the top of the `Makefile` must match the parameter defaults in `src/project.v`.

## Waveforms

The tests write `tb.fst`. Open it with GTKWave (`gtkwave tb.fst tb.gtkw`) or Surfer.