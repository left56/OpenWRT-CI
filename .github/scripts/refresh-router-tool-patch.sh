#!/usr/bin/env bash
# Current luci-mod-status assigns statusUI before opening the view.
# The packaged patch still expects the older one-line callback.
set -euo pipefail

patch_file=./package/emortal/luci-app-router-tool/patches/003-align-overview-port-traffic-counters.patch
template=./feeds/luci/modules/luci-mod-status/ucode/template/admin_status/index.ut
[[ -f "$patch_file" && -f "$template" ]] || exit 0

python3 - "$patch_file" "$template" <<'PY'
import pathlib
import subprocess
import sys
import tempfile

patch_path = pathlib.Path(sys.argv[1])
template = pathlib.Path(sys.argv[2]).read_text()
source = patch_path.read_text()
marker = "--- a/root/usr/share/ucode/luci/template/admin_status/overview-router-tool.ut\n"
if marker not in source:
    raise SystemExit("router-tool overview patch no longer changes the status template")
prefix = source.split(marker, 1)[0]
lines = template.splitlines()
try:
    start = next(index for index, line in enumerate(lines) if "statusUI = ui;" in line)
except StopIteration:
    raise SystemExit("current status template does not assign statusUI before the view")
context = lines[start - 1:start + 4]
if not any("instantiateView" in line and "status/index" in line for line in context):
    raise SystemExit("current status template no longer opens status/index")
body = ["@@ -{},{} +{},{} @@".format(start - 1, len(context), start - 1, len(context))]
for line in context:
    if "instantiateView" in line and "status/index" in line:
        body.append("-" + line)
        body.append("+" + line.replace("status/index", "status/index-router-tool"))
    else:
        body.append(" " + line)
patch_path.write_text(prefix + marker + "+++ b/root/usr/share/ucode/luci/template/admin_status/overview-router-tool.ut\n" + "\n".join(body) + "\n")
source = patch_path.read_text()

template_hunk = source.split(marker, 1)[1]
with tempfile.TemporaryDirectory() as directory:
    target = pathlib.Path(directory, "root/usr/share/ucode/luci/template/admin_status/overview-router-tool.ut")
    target.parent.mkdir(parents=True)
    target.write_text(template)
    single = pathlib.Path(directory, "template.patch")
    single.write_text(marker + template_hunk)
    subprocess.run(
        ["patch", "--dry-run", "-p1", f"--directory={directory}", "-i", str(single)],
        check=True,
        stdout=subprocess.DEVNULL,
    )
PY
