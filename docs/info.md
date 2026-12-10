## How it works

A small parameterised mesh network-on-chip. This build is a 3x1 mesh: three XY-routed routers in a row, each with one on-chip node, and an off-chip 4-bit link at each end.

```
EXT_A --[R0]--[R1]--[R2]-- EXT_B
         |     |     |
        N0    N1    N2
```

R1 is a pure transit hop: traffic between EXT_A and N2 or EXT_B passes through it, and traffic from both links competes for its outputs.

### Addresses

| Address | Endpoint |
|---|---|
| 0 | node 0 (4-byte scratchpad + echo) |
| 1 | node 1 (echo) |
| 2 | node 2 (echo) |
| 3 | EXT_A (link A, on R0) |
| 4 | EXT_B (link B, on R2) |

### Flits

Every packet is one 16-bit flit:

| Bits | Field |
|---|---|
| 15:13 | destination address |
| 12:10 | source address |
| 9:8 | op |
| 7:0 | data |

| op | Name | What a node does |
|---|---|---|
| 0 | SET_ADDR | scratchpad pointer = data |
| 1 | WRITE | mem[ptr] = data, then ptr++ |
| 2 | READ | replies to the source with mem[ptr], then ptr++ |
| 3 | ECHO | replies to the source with the same data |

Replies carry the node's own address as the source and the same op. A flit addressed to EXT_A or EXT_B is delivered to that link unchanged, whatever its op.

Routers have a 1-flit buffer on each mesh input and a round-robin arbiter on each output. XY routing on a mesh cannot deadlock.

### Off-chip links

Each link carries 4 bits each way. A flit is sent as 4 nibbles, bits 15:12 first. Every nibble uses a 4-phase handshake:

1. The sender puts the nibble on its data pins, then raises req.
2. The receiver latches the nibble and raises ack.
3. The sender drops req.
4. The receiver drops ack.

The chip synchronises req and ack with two flip-flops, so the other side can use any clock or be bit-banged in software. Both sides restart at nibble 0 after reset. A flit takes about 40 chip clock cycles to cross a link, plus whatever time the other side takes.

| Link | Into chip | Out of chip |
|---|---|---|
| A | data `ui[3:0]`, req `ui[4]`, chip acks on `uo[4]` | data `uo[3:0]`, req `uo[5]`, you ack on `ui[5]` |
| B | data `uio[3:0]`, req `ui[6]`, chip acks on `uo[6]` | data `uio[7:4]`, req `uo[7]`, you ack on `ui[7]` |

## How to test

Use the RP2350 on the devboard to bit-bang link A (and link B for the last check). After reset:

1. **Echo:** send `0x2F5A` (to node 1, from EXT_A, ECHO, data `0x5A`) on link A. Link A should return `0x675A` (to EXT_A, from node 1, ECHO, `0x5A`). Repeat for nodes 0 and 2.
2. **Scratchpad:** send `0x0C00` (SET_ADDR 0), then `0x0D11` (WRITE `0x11`), then `0x0C00` again, then `0x0E00` (READ). Link A should return `0x6211`.
3. **Through the mesh:** send `0x8C42` (to EXT_B, from EXT_A) on link A. It should come out unchanged on link B, after passing through all three routers.

## External hardware

None required: the devboard's RP2350 can drive both links. To build a bigger network, connect an FPGA, or another chip using the same link protocol, to either link.