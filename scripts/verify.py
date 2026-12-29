"""Require a clean simulation and an independent negative control."""
from pathlib import Path
import subprocess
import re

out = Path("build")
def run(name, *args):
    job = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                         text=True, timeout=180)
    (out / (name + ".log")).write_text(job.stdout)
    return job.returncode, job.stdout

def results(log):
    return [line for line in log.splitlines() if line.startswith(("PASS ", "STALL "))]

trace = out / "trace.vcd"
trace.unlink(missing_ok=True)
code, clean = run("verilator","build/obj/Vtop")
assert code == 0 and trace.stat().st_size > 500, clean
rows = results(clean)
assert sum(line.startswith("PASS ") for line in rows) == 1, clean
rc, fault = run("fault","build/obj/Vtop","+FAULT")
assert "AXI read mismatch" in fault and not any(line.startswith("PASS ") for line in results(fault)), fault
assert rc != 0, fault
rows.append("DETECTED AXI read mismatch")
rc, stall = run("unstable","build/obj/Vtop","+UNSTABLE")
assert rc != 0 and "W stall violation" in stall and "PASS AXI" not in stall, stall
rows.append("DETECTED W stall violation")
report = "\n".join(rows)+"\n"
(out / "summary.txt").write_text(report)
print(report,end="")
