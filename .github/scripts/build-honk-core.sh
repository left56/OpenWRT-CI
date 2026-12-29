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

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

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

git init -q "$TMP_DIR/doona"
git -C "$TMP_DIR/doona" fetch --quiet --depth 1 "$DOONA_REPOSITORY" "$DOONA_COMMIT"
git -C "$TMP_DIR/doona" checkout --quiet FETCH_HEAD

IFS=$'\t' read -r DOONA_SOURCE_VERSION DOONA_SOURCE_PNPM_VERSION < <(
	python3 - "$TMP_DIR/doona/package.json" <<'PYEOF'
import json
import sys
from pathlib import Path

data = json.loads(Path(sys.argv[1]).read_text())
version = data.get("version", "")
if not version:
    raise SystemExit("Doona package.json is missing version")
pm = data.get("packageManager", "")
pnpm_version = pm[len("pnpm@"):] if pm.startswith("pnpm@") else ""
print(f"{version}\t{pnpm_version}")
PYEOF
)

DOONA_PATCH_REL=$(sed -n 's/^DOONA_PATCH=//p' "$HONK_ROOT/ci/pins.env")
test -n "$DOONA_PATCH_REL" || { echo "DOONA_PATCH is missing from ci/pins.env" >&2; exit 1; }
DOONA_PATCH_PATH="$HONK_ROOT/$DOONA_PATCH_REL"
test -f "$DOONA_PATCH_PATH" || { echo "Required Doona patch is missing: $DOONA_PATCH_PATH" >&2; exit 1; }
DOONA_PATCH_SHA256=""

if git -C "$TMP_DIR/doona" apply --check "$DOONA_PATCH_PATH" 2>/dev/null; then
	echo "Using feed Doona patch: $DOONA_PATCH_REL"
else
	DOONA_FALLBACK_PATCH="$ROOT/.github/patches/doona-openwrt-rc8.patch"
	if [[ -f "$DOONA_FALLBACK_PATCH" ]] && git -C "$TMP_DIR/doona" apply --check "$DOONA_FALLBACK_PATCH" 2>/dev/null; then
		cp "$DOONA_FALLBACK_PATCH" "$DOONA_PATCH_PATH"
		DOONA_PATCH_SHA256=$(sha256sum "$DOONA_PATCH_PATH" | awk '{print $1}')
		echo "Using fallback Doona patch: .github/patches/doona-openwrt-rc8.patch ($DOONA_PATCH_SHA256)"
	else
		echo "No compatible Doona OpenWrt patch applies to $DOONA_REPOSITORY@$DOONA_COMMIT" >&2
		exit 1
	fi
fi
rm -rf "$TMP_DIR/doona"

python3 - "$HONK_ROOT/ci/pins.env" \
	"DOONA_REPOSITORY=$DOONA_REPOSITORY" \
	"DOONA_COMMIT=$DOONA_COMMIT" \
	"DOONA_VERSION=$DOONA_SOURCE_VERSION" \
	${DOONA_SOURCE_PNPM_VERSION:+"DOONA_PNPM_VERSION=$DOONA_SOURCE_PNPM_VERSION"} \
	${DOONA_PATCH_SHA256:+"DOONA_PATCH_SHA256=$DOONA_PATCH_SHA256"} <<'PYEOF'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
source = path.read_text()
for item in sys.argv[2:]:
    key, value = item.split("=", 1)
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

# Support both current feeds that bundle ci/zig* under $ROOT/ci/ and older
# feeds that still expect Zig wrappers inside the disposable Honk checkout.
python3 - "$BUILD_SCRIPT" "$HONK_ROOT" <<'PYEOF'
from pathlib import Path
import os
import sys

path = Path(sys.argv[1])
honk_root = Path(sys.argv[2])
source = path.read_text()
bundled_check = 'test -x "$ROOT/ci/zigcc"'
bundled_tools = [honk_root / "ci" / tool for tool in ("zigcc", "zigcxx", "zig-bindgen-env")]
if bundled_check in source and all(tool.is_file() and os.access(tool, os.X_OK) for tool in bundled_tools):
    print("Feed bundles Zig wrappers under ci/; keeping ci/build-core.sh unchanged")
    raise SystemExit(0)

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

# Ensure the core validation patch matches the selected Honk fork revision.
git init -q "$TMP_DIR/honk"
git -C "$TMP_DIR/honk" fetch --quiet --depth 1 "$HONK_REPOSITORY" "$CORE_COMMIT"
git -C "$TMP_DIR/honk" checkout --quiet FETCH_HEAD

HONK_PATCH_PATH="$HONK_ROOT/ci/patches/honk-core-config-validate.patch"
test -f "$HONK_PATCH_PATH" || { echo "Required Honk patch is missing: $HONK_PATCH_PATH" >&2; exit 1; }
if git -C "$TMP_DIR/honk" apply --check "$HONK_PATCH_PATH" 2>/dev/null; then
	echo "Using feed Honk patch: ci/patches/honk-core-config-validate.patch"
else
	selected_patch=""
	for candidate in \
		"$HONK_ROOT/ci/patches/honk-core-config-validate-linux66.patch" \
		"$ROOT/.github/patches/honk-core-config-validate-pre-beta8.patch"; do
		if [[ -f "$candidate" ]] && git -C "$TMP_DIR/honk" apply --check "$candidate" 2>/dev/null; then
			selected_patch="$candidate"
			break
		fi
	done
	if [[ -z "$selected_patch" ]]; then
		echo "No compatible Honk config-validate patch applies to $HONK_REPOSITORY@$CORE_COMMIT" >&2
		exit 1
	fi
	cp "$selected_patch" "$HONK_PATCH_PATH"
	echo "Using fallback Honk patch: $selected_patch"
fi
rm -rf "$TMP_DIR/honk"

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
