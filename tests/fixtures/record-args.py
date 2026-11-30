# Test double for a native agent CLI: records argv, cwd and the winsquad
# environment as JSON, then exits with WS_FAKE_EXIT (default 0).
# Python splits its Windows command line with the C runtime rules, like the
# Node, Rust and Bun based agent CLIs do.
import json
import os
import sys
import time

out = os.environ["WS_FAKE_OUT"]
data = {
    "args": sys.argv[1:],
    "cwd": os.getcwd(),
    "task": os.environ.get("WINSQUAD_TASK"),
    "home": os.environ.get("WINSQUAD_HOME"),
    "custom": os.environ.get("WS_CUSTOM"),
}
with open(out, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=True)
sleep = float(os.environ.get("WS_FAKE_SLEEP", "0"))
if sleep:
    time.sleep(sleep)
sys.exit(int(os.environ.get("WS_FAKE_EXIT", "0")))
