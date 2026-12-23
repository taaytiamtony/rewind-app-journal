"""Run from the root of a clean macOS checkout. No network required."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

parser = argparse.ArgumentParser()
parser.add_argument('--no-window', action='store_true', help='Skip WebKit on headless runners')
options = parser.parse_args()
name = json.loads(Path("GUI/config.json").read_text())["name"]
subprocess.run(['swift','rewind.swift','--test'], check=True)
subprocess.run([sys.executable,'-IB','GUI/build.py'],check=True)
app = Path(name+'.app/Contents')
subprocess.run(['plutil','-lint',app/'Info.plist'],check=True)
if not options.no_window:
    subprocess.run([app/'MacOS/Desktop','--ui-test'],check=True,timeout=60)
