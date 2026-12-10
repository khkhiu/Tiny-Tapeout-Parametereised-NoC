# SPDX-License-Identifier: Apache-2.0
# Tests for the parameterised mesh NoC.
#
# The two off-chip links are driven from Python with the same 4-phase
# req/ack protocol the FPGA / RP2350 will use, with random delays on every
# step so clock-domain timing is exercised.

import os
import random
from collections import defaultdict

import cocotb
from cocotb.clock import Clock
from cocotb.queue import Queue
from cocotb.triggers import ClockCycles, RisingEdge

MESH_X = int(os.environ.get("MESH_X", 2))
MESH_Y = int(os.environ.get("MESH_Y", 2))
SPAD0_DEPTH = int(os.environ.get("SPAD0_DEPTH", 8))
NODE_SPAD = int(os.environ.get("NODE_SPAD", 0))
ADDR_W = int(os.environ.get("ADDR_W", 3))
NN = MESH_X * MESH_Y
EXT_A = NN
EXT_B = NN + 1
NIB = (2 * ADDR_W + 10 + 3) // 4

OP_SET, OP_WR, OP_RD, OP_ECHO = 0, 1, 2, 3


def flit(dest, src, op, data):
    return (dest << (ADDR_W + 10)) | (src << 10) | (op << 8) | (data & 0xFF)


def unflit(f):
    return (
        (f >> (ADDR_W + 10)) & ((1 << ADDR_W) - 1),
        (f >> 10) & ((1 << ADDR_W) - 1),
        (f >> 8) & 3,
        f & 0xFF,
    )


def val(sig):
    v = sig.value
    return v.to_unsigned() if hasattr(v, "to_unsigned") else v.integer


class Pins:
    """Shadow copies of ui_in / uio_in so several coroutines can each own bits."""

    def __init__(self, dut):
        self.dut = dut
        self.ui = 0
        self.uio = 0
        dut.ui_in.value = 0
        dut.uio_in.value = 0

    def set_ui(self, bit, v):
        self.ui = (self.ui & ~(1 << bit)) | ((v & 1) << bit)
        self.dut.ui_in.value = self.ui

    def set_ui_nib(self, lsb, v):
        self.ui = (self.ui & ~(0xF << lsb)) | ((v & 0xF) << lsb)
        self.dut.ui_in.value = self.ui

    def set_uio_nib(self, lsb, v):
        self.uio = (self.uio & ~(0xF << lsb)) | ((v & 0xF) << lsb)
        self.dut.uio_in.value = self.uio


class Link:
    """Off-chip side of one link (what the FPGA / RP2350 has to do)."""

    def __init__(self, dut, pins, name, max_delay=4):
        self.dut, self.pins, self.name = dut, pins, name
        self.max_delay = max_delay
        self.rx = Queue()
        self.sent = 0
        if name == "A":
            self.req_bit, self.ack_bit = 4, 5      # our req into chip, our ack to chip
            self.chip_ack_bit, self.chip_req_bit = 4, 5
        else:
            self.req_bit, self.ack_bit = 6, 7
            self.chip_ack_bit, self.chip_req_bit = 6, 7
        self.addr = EXT_A if name == "A" else EXT_B

    def _set_data(self, v):
        if self.name == "A":
            self.pins.set_ui_nib(0, v)
        else:
            self.pins.set_uio_nib(0, v)

    def _chip_data(self):
        if self.name == "A":
            return val(self.dut.uo_out) & 0xF
        return (val(self.dut.uio_out) >> 4) & 0xF

    def _bit(self, sig, b):
        return (val(sig) >> b) & 1

    async def _delay(self):
        n = random.randint(0, self.max_delay)
        if n:
            await ClockCycles(self.dut.clk, n)

    async def send(self, f):
        for i in reversed(range(NIB)):
            self._set_data((f >> (4 * i)) & 0xF)
            await RisingEdge(self.dut.clk)           # data before req
            await self._delay()
            self.pins.set_ui(self.req_bit, 1)
            while not self._bit(self.dut.uo_out, self.chip_ack_bit):
                await RisingEdge(self.dut.clk)
            await self._delay()
            self.pins.set_ui(self.req_bit, 0)
            while self._bit(self.dut.uo_out, self.chip_ack_bit):
                await RisingEdge(self.dut.clk)
        self.sent += 1

    async def receiver(self):
        acc, n = 0, 0
        while True:
            while not self._bit(self.dut.uo_out, self.chip_req_bit):
                await RisingEdge(self.dut.clk)
            acc = (acc << 4) | self._chip_data()
            await self._delay()
            self.pins.set_ui(self.ack_bit, 1)
            while self._bit(self.dut.uo_out, self.chip_req_bit):
                await RisingEdge(self.dut.clk)
            await self._delay()
            self.pins.set_ui(self.ack_bit, 0)
            n += 1
            if n == NIB:
                await self.rx.put(acc)
                acc, n = 0, 0

    async def expect(self, timeout=20000):
        for _ in range(timeout):
            if not self.rx.empty():
                return self.rx.get_nowait()
            await RisingEdge(self.dut.clk)
        raise AssertionError(f"link {self.name}: timed out waiting for a flit")


async def setup(dut, max_delay=4):
    try:
        clock = Clock(dut.clk, 10, unit="us")
    except TypeError:
        clock = Clock(dut.clk, 10, units="us")
    cocotb.start_soon(clock.start())
    pins = Pins(dut)
    dut.ena.value = 1
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 2)
    a = Link(dut, pins, "A", max_delay)
    b = Link(dut, pins, "B", max_delay)
    cocotb.start_soon(a.receiver())
    cocotb.start_soon(b.receiver())
    return a, b


@cocotb.test()
async def test_pins(dut):
    """Output enables and idle levels after reset."""
    await setup(dut)
    assert val(dut.uio_oe) == 0xF0
    assert val(dut.uo_out) & 0xF0 == 0, "no req/ack should be high when idle"


@cocotb.test()
async def test_echo_every_node(dut):
    """Both links ping every on-chip node; replies come back to the sender."""
    a, b = await setup(dut)
    for link in (a, b):
        for node in range(NN):
            d = random.randrange(256)
            await link.send(flit(node, link.addr, OP_ECHO, d))
            got = unflit(await link.expect())
            assert got == (link.addr, node, OP_ECHO, d), \
                f"link {link.name} node {node}: got {got}"
    dut._log.info(f"echo OK on all {NN} nodes from both links")


@cocotb.test()
async def test_scratchpad(dut):
    """Write then read back node 0's scratchpad through link A."""
    a, b = await setup(dut)
    data = [random.randrange(256) for _ in range(SPAD0_DEPTH)]
    await a.send(flit(0, EXT_A, OP_SET, 0))
    for d in data:
        await a.send(flit(0, EXT_A, OP_WR, d))
    await a.send(flit(0, EXT_A, OP_SET, 0))
    for d in data:
        await a.send(flit(0, EXT_A, OP_RD, 0))
        got = unflit(await a.expect())
        assert got == (EXT_A, 0, OP_RD, d), f"got {got}, expected data {d}"


@cocotb.test()
async def test_ext_to_ext(dut):
    """A and B talk straight to each other through the mesh, at the same time."""
    a, b = await setup(dut)
    fa = [flit(EXT_B, EXT_A, random.randrange(4), random.randrange(256)) for _ in range(6)]
    fb = [flit(EXT_A, EXT_B, random.randrange(4), random.randrange(256)) for _ in range(6)]

    async def burst(link, flits):
        for f in flits:
            await link.send(f)

    ta = cocotb.start_soon(burst(a, fa))
    tb = cocotb.start_soon(burst(b, fb))
    for f in fa:
        assert await b.expect() == f
    for f in fb:
        assert await a.expect() == f
    await ta
    await tb


@cocotb.test()
async def test_stress(dut):
    """Both links fire random traffic at random destinations at once.
    Checks that nothing is lost or duplicated and that each source's
    flits arrive in order."""
    a, b = await setup(dut, max_delay=6)
    random.seed(1234)
    N = 60
    expected = {"A": defaultdict(list), "B": defaultdict(list)}

    def plan(link, other):
        flits = []
        for _ in range(N):
            if random.random() < 0.3:
                d = random.randrange(256)
                f = flit(other.addr, link.addr, OP_SET, d)  # node ignores; ext just receives
                expected[other.name][link.addr].append(f)
            else:
                node = random.randrange(NN)
                d = random.randrange(256)
                f = flit(node, link.addr, OP_ECHO, d)
                expected[link.name][node].append(flit(link.addr, node, OP_ECHO, d))
            flits.append(f)
        return flits

    pa, pb = plan(a, b), plan(b, a)

    async def burst(link, flits):
        for f in flits:
            await link.send(f)

    ta = cocotb.start_soon(burst(a, pa))
    tb = cocotb.start_soon(burst(b, pb))
    await ta
    await tb

    for link in (a, b):
        total = sum(len(v) for v in expected[link.name].values())
        got = defaultdict(list)
        for _ in range(total):
            f = await link.expect()
            got[unflit(f)[1]].append(f)   # group by src
        for src, flits in expected[link.name].items():
            assert got[src] == flits, f"link {link.name}, src {src}: order or content mismatch"
        assert a.rx.empty() if link is a else b.rx.empty()
    dut._log.info(f"stress OK: {2*N} flits in, all replies accounted for")
