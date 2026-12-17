"""hide-paths.py <engine folder> <this repository's folder>

The compiler writes the folder it worked in into what it builds, and that names the person who built it. This puts
a neutral path of the same length in its place. Wine only ever compares those paths with each other.
"""
import os
import subprocess
import sys

engine, here = sys.argv[1], sys.argv[2].rstrip("/").encode()
neutral = b"/port".ljust(len(here), b"_")
assert len(neutral) == len(here), "the repository's path is too short"
changed = 0
for folder, _, names in os.walk(engine):
    for name in names:
        path = os.path.join(folder, name)
        if os.path.islink(path):
            continue
        with open(path, "rb") as file:
            data = file.read()
        if here not in data:
            continue
        signed = data[:4] in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe") and not subprocess.run(["codesign", "-d", path], capture_output=True).returncode
        with open(path, "r+b") as file:
            file.write(data.replace(here, neutral))
        if signed:   # a signature covers the text; one that had none stays without
            subprocess.run(["codesign", "-f", "-s", "-", "--preserve-metadata=identifier,entitlements,flags", path], check=True, capture_output=True)
        changed += 1
print(f"Took the build folder's path out of {changed} files")
