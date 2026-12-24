#!/usr/bin/env python3
"""Keep opening the app while its servers are patched, and count what fails (#958).

watch_app.py run DIR URL    open URL two or three times a second until DIR/stop exists
watch_app.py stop DIR       stop it, and print the counts as JSON

Every request is a new connection, like a new visitor. Failures are never retried.
"""
import json
import os
import re
import ssl
import sys
import time
import urllib.request


def run(folder, url):
    context = ssl._create_unverified_context()  # the demo certificate is self-signed
    result = {"sent": 0, "failed": 0, "served_by": {}, "failures": []}
    started = time.time()
    while not os.path.exists(f"{folder}/stop"):
        result["sent"] += 1
        try:
            with urllib.request.urlopen(url, context=context, timeout=5) as reply:
                page = reply.read().decode(errors="replace")
            name = re.search(r"<title>([^\s<]+)", page)
            name = name.group(1) if name else "unknown"
            result["served_by"][name] = result["served_by"].get(name, 0) + 1
        except Exception as error:
            result["failed"] += 1
            if len(result["failures"]) < 10:
                result["failures"].append(f"{time.strftime('%H:%M:%S')} {error}")
        time.sleep(0.25)
    result["seconds"] = round(time.time() - started)
    with open(f"{folder}/result.tmp", "w") as handle:
        json.dump(result, handle)
    os.replace(f"{folder}/result.tmp", f"{folder}/result.json")


def stop(folder):
    open(f"{folder}/stop", "w").close()
    for _ in range(60):
        if os.path.exists(f"{folder}/result.json"):
            print(open(f"{folder}/result.json").read())
            return
        time.sleep(0.5)
    sys.exit("The request counter is not running, so there are no counts.")


if __name__ == "__main__":
    {"run": run, "stop": stop}[sys.argv[1]](*sys.argv[2:])
