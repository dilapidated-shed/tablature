"""Read-only host collector for an already connected Android target.

Invoke with an explicit adb path and serial, exact foreground picker package,
output directory, sample count and optional interval in seconds. Never installs
or changes device settings. Run separate sessions for time and memory.
"""
import argparse
import concurrent.futures
import pathlib
import re
import subprocess
import time

app = "org.isomorphisms.chordreader.dev"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("adb")
parser.add_argument("serial")
parser.add_argument("picker", help="Resolve with adb shell dumpsys activity activities while picker is visible")
parser.add_argument("out", type=pathlib.Path)
parser.add_argument("samples", type=int)
parser.add_argument("--interval", type=float, default=1)
args = parser.parse_args()
if not re.fullmatch(r"[A-Za-z0-9_.]+", args.picker) or args.picker == app or args.samples < 1:
    parser.error("Provide the separate picker package and a positive sample count")
args.out.mkdir(parents=True,exist_ok=False)

def adb(*command):
    return subprocess.run([args.adb,"-s",args.serial,*command],capture_output=True,
        text=True,timeout=30,check=True).stdout

def capture(package):
    start=time.time_ns()
    data=adb("shell","dumpsys","meminfo",package)
    end=time.time_ns()
    return f"host_start_ns={start} host_end_ns={end}\n"+data

with (args.out/"identity.txt").open("w") as output:
    for key in ("ro.product.model","ro.build.version.release","ro.build.fingerprint",
                "ro.product.cpu.abilist","ro.kernel.qemu"):
        print(key,adb("shell","getprop",key).strip(),file=output)
    print("machine",adb("shell","uname","-m").strip(),file=output)
    for package in (app,args.picker):
        print(package,file=output)
        for line in adb("shell","dumpsys","package",package).splitlines():
            if "versionCode=" in line or "versionName=" in line: print(line,file=output)
    print("device_epoch",adb("shell","date","+%s"),"host_ns",time.time_ns(),file=output)
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    for index in range(args.samples):
        start=time.monotonic()
        jobs={name:pool.submit(capture,name) for name in (app,args.picker)}
        for name,job in jobs.items():
            (args.out/f"{index:04d}-{name}.txt").write_text(job.result())
        if index+1 < args.samples:
            time.sleep(max(0,args.interval-(time.monotonic()-start)))
markers=("STREAM_READ ", "EVENT_LATENCY ", "VIEW_PRESENT ", "IDRIC_REQUEST ", "PRIVATE_WRITE ")
with (args.out/"events.txt").open("w") as output:
    for line in adb("logcat","-d","-v","epoch","-s","ChordReader:I").splitlines():
        if any(marker in line for marker in markers): print(line,file=output)
