#!/usr/bin/env bash
# Current luci-mod-status assigns statusUI before opening the view.
# The packaged patch still expects the older one-line callback.
set -euo pipefail

router_tool_dir=""
for candidate in ./package/viking/luci-app-router-tool ./package/emortal/luci-app-router-tool; do
    if [[ -d "$candidate" ]]; then
        router_tool_dir="$candidate"
        break
    fi
done
[[ -n "$router_tool_dir" ]] || exit 0

patch_file="$router_tool_dir/patches/003-align-overview-port-traffic-counters.patch"
template=./feeds/luci/modules/luci-mod-status/ucode/template/admin_status/index.ut
wireless_patch="$router_tool_dir/patches/004-integrate-wireless-settings.patch"
wireless=./feeds/luci/modules/luci-mod-network/htdocs/luci-static/resources/view/network/wireless.js
[[ -f "$patch_file" && -f "$template" ]] || exit 0
[[ -f "$wireless_patch" && -f "$wireless" ]] || wireless_patch=""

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
prefix, template_hunk = source.split(marker, 1)

def can_apply(hunk):
    with tempfile.TemporaryDirectory() as directory:
        target = pathlib.Path(directory, "root/usr/share/ucode/luci/template/admin_status/overview-router-tool.ut")
        target.parent.mkdir(parents=True)
        target.write_text(template)
        single = pathlib.Path(directory, "template.patch")
        single.write_text(marker + hunk)
        result = subprocess.run(
            ["patch", "--dry-run", "-p1", f"--directory={directory}", "-i", str(single)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return result.returncode == 0

if can_apply(template_hunk):
    raise SystemExit(0)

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

if [[ -n "$wireless_patch" ]]; then
python3 - "$wireless_patch" "$wireless" <<'PY'
import pathlib
import subprocess
import sys
import tempfile

patch_path = pathlib.Path(sys.argv[1])
current = pathlib.Path(sys.argv[2]).read_text().splitlines()
original = patch_path.read_text().splitlines(keepends=True)
file_marker = "--- a/htdocs/luci-static/resources/view/network/wireless-router-tool.js\n"
start = next(index for index, line in enumerate(original) if line == file_marker)
later = [index for index in range(start + 2, len(original)) if original[index].startswith("--- a/")]
end = later[0] if later else len(original)
prefix, file_patch, suffix = original[:start], original[start:end], original[end:]

with tempfile.TemporaryDirectory() as directory:
    target = pathlib.Path(directory, "htdocs/luci-static/resources/view/network/wireless-router-tool.js")
    target.parent.mkdir(parents=True)
    target.write_text("\n".join(current) + "\n")
    dry_run = subprocess.run(
        ["patch", "--dry-run", "-p1", f"--directory={directory}", "-i", str(patch_path.resolve())],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    if dry_run.returncode == 0:
        raise SystemExit(0)

with tempfile.TemporaryDirectory() as directory:
    target = pathlib.Path(directory, "wireless.js")
    target.write_text("\n".join(current) + "\n")
    replay = subprocess.run(["patch", str(target)], input="".join(file_patch).encode(), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if replay.returncode != 0:
        raise SystemExit(replay.stderr.decode() or "wireless patch could not be replayed")
    expected = target.read_text().splitlines()

def diff_hunks(before, after):
    import difflib
    lines = list(difflib.unified_diff(before, after, n=3, lineterm=""))
    return [line + "\n" for line in lines if not line.startswith(("---", "+++"))]

rebuilt = prefix + [
    file_marker,
    "+++ b/htdocs/luci-static/resources/view/network/wireless-router-tool.js\n",
    *diff_hunks(current, expected),
] + suffix
patch_path.write_text("".join(rebuilt))
with tempfile.TemporaryDirectory() as directory:
    target = pathlib.Path(directory, "htdocs/luci-static/resources/view/network/wireless-router-tool.js")
    target.parent.mkdir(parents=True)
    target.write_text("\n".join(current) + "\n")
    subprocess.run(["patch", "-p1", f"--directory={directory}", "-i", str(patch_path.resolve())], check=True, stdout=subprocess.DEVNULL)
PY
fi

