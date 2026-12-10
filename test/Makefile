# Makefile
# See https://docs.cocotb.org/en/stable/quickstart.html for more info

# defaults
SIM ?= icarus
TOPLEVEL_LANG ?= verilog
SRC_DIR = $(PWD)/../src
PROJECT_SOURCES = project.v noc_mesh.v noc_router.v noc_fifo.v noc_node.v noc_link.v

# Parameter sweep, e.g.  make MESH_X=3 MESH_Y=2 FIFO_DEPTH=2
# ADDR_W must satisfy MESH_X*MESH_Y + 2 <= 2**ADDR_W
MESH_X      ?= 2
MESH_Y      ?= 2
ADDR_W      ?= 3
FIFO_DEPTH  ?= 1
SPAD0_DEPTH ?= 8
NODE_SPAD   ?= 0
export MESH_X MESH_Y ADDR_W FIFO_DEPTH SPAD0_DEPTH NODE_SPAD

ifneq ($(GATES),yes)

# RTL simulation:
SIM_BUILD     = sim_build/rtl
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
COMPILE_ARGS  += -Ptb.MESH_X=$(MESH_X) -Ptb.MESH_Y=$(MESH_Y) -Ptb.ADDR_W=$(ADDR_W) \
                 -Ptb.FIFO_DEPTH=$(FIFO_DEPTH) -Ptb.SPAD0_DEPTH=$(SPAD0_DEPTH) \
                 -Ptb.NODE_SPAD=$(NODE_SPAD)

else

# Gate level simulation (uses the default parameters baked into the netlist):
SIM_BUILD       = sim_build/gl
COMPILE_ARGS    += -DGL_TEST
COMPILE_ARGS    += -DFUNCTIONAL
COMPILE_ARGS    += -DUSE_POWER_PINS
COMPILE_ARGS    += -DSIM
COMPILE_ARGS    += -DUNIT_DELAY=\#1
# The TT GitHub Action sets these for your shuttle's PDK; check the template's
# test/Makefile for the GF180 cell library paths and copy them here.
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v

endif

# Allow sharing configuration between design and testbench via `include`:
COMPILE_ARGS 		+= -I$(SRC_DIR)

# Include the testbench sources:
VERILOG_SOURCES += $(PWD)/tb.v
TOPLEVEL = tb

# MODULE is the basename of the Python test file
MODULE = test

# include cocotb's make rules to take care of the simulator setup
include $(shell cocotb-config --makefiles)/Makefile.sim
