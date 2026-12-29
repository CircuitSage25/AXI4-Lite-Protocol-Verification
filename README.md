# AXI4-Lite protocol verification

[![Regression](https://github.com/CircuitSage25/AXI4-Lite-Protocol-Verification/actions/workflows/verify.yml/badge.svg?branch=main)](https://github.com/CircuitSage25/AXI4-Lite-Protocol-Verification/actions/workflows/verify.yml) · [RTL](rtl/axi_regs.v) · [Testbench](tb/bench.sv) · [Synthesis](results/synthesis.txt) · [Run summary](results/summary.txt)

Exercise independent address and data handshakes, byte strobes, delayed responses and reset cancellation on a four-register AXI4-Lite peripheral. The bench checks **96 coverage bins** and all 256 byte addresses.

## Simulation Results (Required)

The target must buffer either half of a write. A simultaneous read on its commit edge must see the old word. Read and write responses must remain stable while stalled.

![Annotated simulation reference](results/simulation.png)

The annotated reference uses the clean Verilator trace. Buses are hexadecimal.

## Simulation Results (Observed)

The write address arrives first. The read on the commit edge returns zero. At **118 ns**, `rvalid=1` and `rdata=1234ABCD` while the consumer still holds `rready=0`.

![Native GTKWave capture of AXI4-Lite protocol verification](results/gtkwave.png)

<sub>Native GTKWave 3.3.121 · [Recorded results](results/summary.txt)</sub>

## Architecture and checks

```mermaid
flowchart LR
 AW[AW address] --> P[Write buffer]
 W[W data and strobes] --> P
 P --> R[Four registers] --> RD[Read response]
 AR[AR address] --> RD
 P --> B[Write response]
 RD --> C[Scoreboard and assertions]
 B --> C
```

This standalone bench uses a [snapshot of the register target](https://github.com/CircuitSage25/AXI4-Lite-Controller/blob/4390ce9d574c5a651b21f4dd31c03ef9d54428d2/rtl/design.v). Each transfer uses one 32-bit word and an 8-bit byte address. Only offsets `00`, `04`, `08` and `0C` are mapped. Other addresses return `SLVERR` and leave the bank unchanged.

The scoreboard builds a 32-bit byte mask from `WSTRB`. It checks both the pre-write and post-write values and drains B and R separately. Five assertions cover stable payloads after a stall. The coverage counters cross three write arrival orders, 16 strobe masks and two response delay patterns. Separate resets cancel an address, a data beat and a pair of pending responses. One negative test flips the bottom read bit.

A directed case holds all three request channels valid for four blocked rising edges while the previous responses occupy both slots. The second read returns `11223344`. The next write enables byte lanes 0 and 2, producing `11BB33DD` on final readback. The test fails if any request channel skips the stall. A separate `+UNSTABLE` run changes WDATA during the stall and must trigger the W-channel stability assertion.

The stalled-cycle total counts clock edges with a blocked B or R response once, even when both are blocked. The AW, W and AR counters count each blocked request separately.

## Verification results

```text
STALL AW=4 W=4 AR=4 | masked readback=11BB33DD
PASS AXI | 644 writes | 1287 reads | 252 invalid addresses | 96/96 bins | 1478 stalled cycles
DETECTED AXI read mismatch
DETECTED W stall violation
```

The recorded run used Verilator 5.054 and Yosys 0.52. The [runner](scripts/verify.py) requires a passing clean run and the intended failures in two separate fault runs. The [synthesis script](scripts/synth.py) runs Yosys on the RTL alone. Generic cell counts depend on the Yosys version.

## Reproduce the run

Use Ubuntu 24.04 and Python 3.12. Run these commands from the repository root.

```sh
sudo apt-get update
sudo apt-get install -y g++ perl make git yosys python3-venv
python3 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt
make verify
python3 scripts/check.py
```

The [Makefile](Makefile) writes generated files to `build/`. The [workflow](.github/workflows/verify.yml) reruns the checks on every push. Open the simulation on a Linux desktop with the following commands.

```sh
sudo apt-get install -y gtkwave
gtkwave -6 -r results/gtkwave.rc build/trace.vcd results/gtkwave.gtkw
```

To regenerate the annotated reference, install Matplotlib in a Python environment and run `python3 scripts/plot.py` after verification. This leaves the native screenshots unchanged.

## Limits and next experiment

The register map, commit latency, single outstanding response per direction and old-data read policy belong to this target. This is a directed regression. Extend it with randomized, independent ready patterns and a configurable response latency.

## Interview questions

**Can W precede AW?**

Yes. The target buffers the accepted data and its strobes until the address arrives.

**What happens when every strobe is zero?**

An aligned write still receives an OKAY response. The model preserves all four bytes.

## References and license

[Verilator guide](https://verilator.org/guide/latest/) · [Yosys](https://yosyshq.readthedocs.io/) · [Arm AMBA AXI specification](https://developer.arm.com/documentation/ihi0022/latest/) · [MIT license](LICENSE) · [Engineering portfolio](https://github.com/CircuitSage25/ECE-Engineering-Portfolio)
