## How it works

A parameterised mesh network-on-chip. `MESH_X` x `MESH_Y` routers are laid out in a grid, each with one small on-chip node, and two off-chip links connect it to the outside world (an FPGA, a microcontroller, or another chip).

```
EXT_A --[R0]--[R1]--[R2]-- EXT_B      (default 3x1)
         |     |     |
        N0    N1    N2
```

### Packets

Every packet is a single flit:

| Bits | Field |
|---|---|
| top `ADDR_W` | destination |
| next `ADDR_W` | source |
| 9:8 | op |
| 7:0 | data |

With the default `ADDR_W = 3` a flit is 16 bits. Addresses `0 .. N-1` are the on-chip nodes (node id = `y * MESH_X + x`), `N` is EXT_A and `N+1` is EXT_B.

Routers use XY routing (first along x, then along y), which cannot deadlock on a mesh. Each router input has a small FIFO, and each output has a round-robin arbiter.

### On-chip nodes

| op | Name | Effect |
|---|---|---|
| 0 | SET_ADDR | scratchpad pointer = data |
| 1 | WRITE | mem[ptr] = data, ptr++ |
| 2 | READ | reply to source with mem[ptr], ptr++ |
| 3 | ECHO | reply to source with the same data |

Node 0 has a `SPAD0_DEPTH`-byte scratchpad (4 by default). The other nodes have `NODE_SPAD` bytes each (0 by default, which makes them echo-only).

### Off-chip links

Each link carries 4 bits in each direction. A flit is sent as 4 nibbles, most significant first, and every nibble uses a 4-phase handshake:

1. The sender puts the nibble on the data pins, then raises req.
2. The receiver latches the data and raises ack.
3. The sender drops req.
4. The receiver drops ack.

req and ack are synchronised on both sides, so the other end can run on any clock or be bit-banged in software. Both ends restart at nibble 0 after reset.

## How to test

From the RP2350, bit-bang link A with the protocol above and send `ECHO` to each node. Each node should reply with its own address as the source. Then write and read back node 0's scratchpad. To check the path through the whole mesh, send a flit addressed to EXT_B from link A and watch it come out on link B.

## External hardware

None required; the devboard's RP2350 can drive both links. To build a real network, connect an FPGA (or the FPGA that hosts the SAP-2 CPU's memory) to either link.