"""
Test whether FastAPI BackgroundTasks + asyncio.create_subprocess_exec works.
Run: docker exec rnaseq-pipeline-v28 python3 /tmp/test_background.py
"""
import asyncio
import subprocess
import sys

async def main():
    r1 = "/data/projects/proj_20260309_200427/input/SRR521461_R1.fastq.gz"
    r2 = "/data/projects/proj_20260309_200427/input/SRR521461_R2.fastq.gz"

    cmd = [
        "fastp",
        "--in1", r1, "--in2", r2,
        "--out1", "/tmp/t_R1.fastq.gz", "--out2", "/tmp/t_R2.fastq.gz",
        "--json", "/tmp/t.fastp.json", "--html", "/tmp/t.fastp.html",
        "--disable_adapter_trimming", "--disable_quality_filtering",
        "--disable_length_filtering", "--thread", "2",
    ]

    print("Testing asyncio.create_subprocess_exec + communicate()...")
    proc = await asyncio.create_subprocess_exec(
        *cmd,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.PIPE,
    )
    stdout, stderr = await proc.communicate()
    print(f"returncode: {proc.returncode}")
    print(f"stderr last line: {stderr.decode().strip().splitlines()[-1] if stderr else 'none'}")

    import os
    for f in ["/tmp/t_R1.fastq.gz", "/tmp/t_R2.fastq.gz", "/tmp/t.fastp.json"]:
        try: os.unlink(f)
        except: pass

    if proc.returncode == 0:
        print("PASS: asyncio subprocess works fine")
    else:
        print("FAIL: non-zero return code")

asyncio.run(main())
