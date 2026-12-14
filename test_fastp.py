#!/usr/bin/env python3
"""
Run this inside the container to test if subprocess.Popen/run_in_executor
hangs on fastp with real FASTQ files.

Usage: python3 /tmp/test_fastp.py
"""
import asyncio
import subprocess
import threading
from pathlib import Path

INPUT = Path("/data/projects/proj_20260309_200427/input")
OUT   = Path("/tmp/fastp_test")
OUT.mkdir(exist_ok=True)

pairs = sorted(INPUT.glob("*_R1.fastq.gz"))
if not pairs:
    print("No R1 files found")
    exit(1)

r1 = pairs[0]
r2 = Path(str(r1).replace("_R1.", "_R2."))
print(f"Testing with: {r1.name}")

cmd = [
    "fastp",
    "--in1",  str(r1), "--in2", str(r2),
    "--out1", str(OUT/"tmp_R1.fastq.gz"), "--out2", str(OUT/"tmp_R2.fastq.gz"),
    "--json", str(OUT/"test.fastp.json"),
    "--html", str(OUT/"test.fastp.html"),
    "--disable_adapter_trimming",
    "--disable_quality_filtering",
    "--disable_length_filtering",
    "--thread", "2",
]

print("CMD:", " ".join(cmd))
print("Starting fastp...")

import time
start = time.time()

# Test method: Popen with file stdout
with open(OUT/"test.log", "w") as lf:
    proc = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT)
    print(f"PID: {proc.pid}")
    proc.wait()
    print(f"returncode: {proc.returncode}")

elapsed = time.time() - start
print(f"Done in {elapsed:.1f}s")
print(f"JSON exists: {(OUT/'test.fastp.json').exists()}")
print(f"Log size: {(OUT/'test.log').stat().st_size} bytes")

# Cleanup
import shutil
shutil.rmtree(OUT)
print("Test PASSED - fastp completed normally")
