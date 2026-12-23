#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build the selected Honk fork branch using the feed's cross-compilation script.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
WRT_ROOT=${1:-"$ROOT/wrt"}
HONK_ROOT="$WRT_ROOT/package/openwrt-honk"
BUILD_SCRIPT="$HONK_ROOT/ci/build-core.sh"
HONK_REPOSITORY=${HONK_REPOSITORY:-https://github.com/left56/honk.git}
HONK_BRANCH=${HONK_BRANCH:-main}
DOONA_REPOSITORY=${DOONA_REPOSITORY:-https://github.com/left56/doona.git}
DOONA_BRANCH=${DOONA_BRANCH:-main}

for path in "$BUILD_SCRIPT" "$HONK_ROOT/ci/pins.env"; do
	test -f "$path" || { echo "Required Honk build input is missing: $path" >&2; exit 1; }
done

case "${WRT_CONFIG:-}" in
	IPQ95XX|MEDIATEK-WIFI-NO|MEDIATEK-WIFI-YES) CORE_ARCHS=aarch64 ;;
	X86) CORE_ARCHS=x86_64 ;;
	*) echo "Unsupported Honk build target: ${WRT_CONFIG:-unset}" >&2; exit 1 ;;
esac

# Resolve the branch once so checkout and provenance refer to the same commit.
CORE_COMMIT=$(git ls-remote --exit-code "$HONK_REPOSITORY" "refs/heads/$HONK_BRANCH" | awk '{print $1}')
test -n "$CORE_COMMIT" || { echo "Honk branch not found: $HONK_BRANCH" >&2; exit 1; }
python3 - "$HONK_ROOT/ci/pins.env" "$HONK_REPOSITORY" "$HONK_BRANCH" "$CORE_COMMIT" <<'PYEOF'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
source = path.read_text()
for key, value in zip(("CORE_REPOSITORY", "CORE_BRANCH", "CORE_COMMIT"), sys.argv[2:]):
    if not re.fullmatch(r"[A-Za-z0-9_./:@+-]+", value):
        raise SystemExit(f"Invalid {key}: {value}")
    source, count = re.subn(rf"^{key}=.*$", lambda _: f"{key}={value}", source, flags=re.M)
    if count != 1:
        raise SystemExit(f"Expected exactly one {key} in pins.env")
path.write_text(source)
PYEOF

# Build the web UI from the fork as well; the feed's default archive is prebuilt.
DOONA_COMMIT=$(git ls-remote --exit-code "$DOONA_REPOSITORY" "refs/heads/$DOONA_BRANCH" | awk '{print $1}')
test -n "$DOONA_COMMIT" || { echo "Doona branch not found: $DOONA_BRANCH" >&2; exit 1; }
python3 - "$HONK_ROOT/ci/pins.env" "$DOONA_REPOSITORY" "$DOONA_COMMIT" <<'PYEOF'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
source = path.read_text()
for key, value in zip(("DOONA_REPOSITORY", "DOONA_COMMIT"), sys.argv[2:]):
    if not re.fullmatch(r"[A-Za-z0-9_./:@+-]+", value):
        raise SystemExit(f"Invalid {key}: {value}")
    source, count = re.subn(rf"^{key}=.*$", lambda _: f"{key}={value}", source, flags=re.M)
    if count != 1:
        raise SystemExit(f"Expected exactly one {key} in pins.env")
path.write_text(source)
PYEOF
(
    cd "$HONK_ROOT"
    ci/build-doona.sh
)
printf '\nPKG_SOURCE_URL:=file://%s/artifacts/cache/\n' "$HONK_ROOT" >> "$HONK_ROOT/luci-app-honk/generated-doona-stage.mk"
echo "Doona build completed: $DOONA_REPOSITORY $DOONA_BRANCH $DOONA_COMMIT"

# The feed builder still expects Zig wrappers removed from Honk upstream.
# Restore the last upstream versions into its disposable source checkout and
# make its otherwise silent executable checks identify missing inputs.
python3 - "$BUILD_SCRIPT" <<'PYEOF'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text()
old = 'test -x "$WORK_DIR/source/ci/zig-bindgen-env"'
new = '''test -x "$WORK_DIR/source/ci/zig-bindgen-env" || {
    git -C "$WORK_DIR/source" fetch --quiet --depth 1 https://github.com/daeuniverse/honk.git 8a9752b20afce00d64dc46b8571e01d8081119b8
    for tool in zigcc zigcxx zig-bindgen-env; do
        git -C "$WORK_DIR/source" show "FETCH_HEAD:ci/$tool" > "$WORK_DIR/source/ci/$tool"
        chmod +x "$WORK_DIR/source/ci/$tool"
    done
}'''
checks = '''test -x "$WORK_DIR/source/ci/zigcc"
test -x "$WORK_DIR/source/ci/zigcxx"
''' + old
if source.count(checks) != 1:
    raise SystemExit("Feed builder Zig wrapper checks changed; review compatibility")
source = source.replace(checks, new + '''
for tool in zigcc zigcxx zig-bindgen-env; do
    test -x "$WORK_DIR/source/ci/$tool" || { echo "Missing Zig wrapper: $tool" >&2; exit 1; }
done''')
path.write_text(source)
PYEOF

(
	cd "$HONK_ROOT"
	CORE_ARCHS="$CORE_ARCHS" ci/build-core.sh
)

STAGE="$HONK_ROOT/honk/generated-stage.mk"
PROVENANCE="$HONK_ROOT/honk/generated-provenance.json"
CACHE="$HONK_ROOT/artifacts/cache"
test -s "$STAGE"
test -s "$PROVENANCE"

# Use the freshly built archives instead of the feed's release assets.
printf '\n# Local CI artifacts built from the selected Honk branch.\nPKG_SOURCE_URL:=file://%s/artifacts/cache/\n' "$HONK_ROOT" >> "$STAGE"

for arch in $CORE_ARCHS; do
	key=$(printf '%s' "$arch" | tr '[:lower:]' '[:upper:]')
	asset=$(sed -n "s/^HONK_ASSET_${key}:=//p" "$STAGE")
	expected=$(sed -n "s/^HONK_HASH_${key}:=//p" "$STAGE")
	test -n "$asset" && test -n "$expected"
	test -s "$CACHE/$asset"
	actual=$(sha256sum "$CACHE/$asset" | awk '{print $1}')
	test "$actual" = "$expected" || {
		echo "Honk core archive hash mismatch: $asset" >&2
		exit 1
	}
	echo "Verified Honk core: $arch $asset $actual"
done

python3 - "$PROVENANCE" "$HONK_REPOSITORY" "$HONK_BRANCH" "$CORE_COMMIT" "$CORE_ARCHS" <<'PYEOF'
import json
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = json.loads(path.read_text())
data["core"]["repository"] = sys.argv[2]
data["core"]["branch"] = sys.argv[3]
data["core"]["commit"] = sys.argv[4]
data["core"]["architectures"] = sys.argv[5].split()
path.write_text(json.dumps(data, indent=2) + "\n")
PYEOF

mkdir -p "$ROOT/build-reports"
cp "$PROVENANCE" "$ROOT/build-reports/honk-core-provenance.json"
echo "Honk core build completed: $HONK_REPOSITORY $HONK_BRANCH $CORE_COMMIT"
