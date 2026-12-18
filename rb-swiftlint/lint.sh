#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)"
readonly SCRIPT_DIR
readonly SWIFTLINT_CONFIG_PATH="$SCRIPT_DIR/swiftlint.yml"
readonly SWIFTFORMAT_CONFIG_PATH="$SCRIPT_DIR/airbnb.swiftformat"

# Homebrew installs on Apple Silicon commonly live in /opt/homebrew/bin.
if [[ "$(uname -m)" == "arm64" ]]; then
  export PATH="/opt/homebrew/bin:$PATH"
fi

# NOTE:
# SwiftLint does not reliably skip nested `.build` directories inside local
# packages (for example `Packages/*/.build`) in this workspace.
# To avoid linting dependency checkouts, we pass only git-tracked `.swift`
# files via SCRIPT_INPUT_FILE_* and `--use-script-input-files`.
#
# SwiftFormat behaves correctly here and does not need this workaround.

check_dependencies() {
  if ! command -v python3 >/dev/null 2>&1; then
    return 0
  fi

  python3 - <<'PY'
import os, re, subprocess, sys

files = subprocess.check_output(["git", "ls-files", "-z", "*.swift"]).decode("utf-8").split("\0")
re_dep_values = re.compile(r'^\s*(?:(?:nonisolated|public|internal|package|private|fileprivate)\s+)*extension\s+DependencyValues\s*\{', re.MULTILINE)
re_dep_key_ext = re.compile(r'^\s*(?:(?:nonisolated|public|internal|package|private|fileprivate)\s+)*extension\s+(\w+)\s*:\s*(?:nonisolated\s+)?(?:Test)?DependencyKey\b', re.MULTILINE)
re_dep_client = re.compile(r'^\s*@DependencyClient\b', re.MULTILINE)
re_generic_struct = re.compile(r'@DependencyClient\s+(?:(?:nonisolated|public|internal|package|private|fileprivate)\s+)*struct\s+\w+\s*<')
re_top_decl = re.compile(r'^(?:(?:nonisolated|public|internal|package|private|fileprivate|final)\s+)*(?:struct|class|actor|enum|protocol|extension)\s+(\w+)', re.MULTILINE)
re_dv_var = re.compile(r'(?:public\s+|internal\s+|package\s+|private\s+|fileprivate\s+)?var\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([A-Za-z_][A-Za-z0-9_<>.? ]*)')
re_live_var = re.compile(r'^\s*(?:(?:public|internal|package|private|fileprivate|nonisolated)\s+)*static\s+var\s+liveValue\b', re.MULTILINE)
re_test_var = re.compile(r'^\s*(?:(?:public|internal|package|private|fileprivate|nonisolated)\s+)*static\s+var\s+testValue\b', re.MULTILINE)
re_test_let = re.compile(r'^\s*(?:(?:public|internal|package|private|fileprivate|nonisolated)\s+)*static\s+let\s+testValue\s*=\s*(.+)$', re.MULTILINE)

errors = []

for rel in files:
    if not rel or not os.path.exists(rel):
        continue
    if "Tests/" in rel or "TestSupport" in rel or rel.endswith("Tests.swift"):
        continue
    with open(rel, "r", encoding="utf-8") as f:
        text = f.read()
    if not ("DependencyValues" in text or "DependencyKey" in text or "@DependencyClient" in text):
        continue

    # 1. DependencyValues properties & types must end in Client (or ClientProtocol)
    for m in re_dep_values.finditer(text):
        idx = m.end()
        depth = 1
        while idx < len(text) and depth > 0:
            if text[idx] == "{":
                depth += 1
            elif text[idx] == "}":
                depth -= 1
            idx += 1
        body = text[m.end():idx - 1]
        for vm in re_dv_var.finditer(body):
            prop = vm.group(1)
            typ = vm.group(2).strip()
            base_typ = typ.split("<")[0].replace("any ", "").rstrip("?").strip()
            ln = text.count("\n", 0, m.end() + vm.start()) + 1
            if not prop.endswith("Client"):
                errors.append(f"{rel}:{ln}: error: DependencyValues property `{prop}` must end with `Client`.")
            if not (base_typ.endswith("Client") or base_typ.endswith("ClientProtocol")):
                errors.append(f"{rel}:{ln}: error: DependencyValues type `{base_typ}` must end with `Client` or `ClientProtocol`.")

    # 2. Contiguous structure: interface -> key -> extension DependencyValues
    m_iface = re_dep_client.search(text)
    m_key = re_dep_key_ext.search(text)
    m_dv = re_dep_values.search(text)
    if m_iface and m_key and m_dv:
        if not (m_iface.start() < m_key.start() < m_dv.start()):
            ln = text.count("\n", 0, m_dv.start()) + 1
            errors.append(f"{rel}:{ln}: error: Dependency file must be ordered: interface, DependencyKey extension, then extension DependencyValues.")
        else:
            between_key_dv = text[m_key.end():m_dv.start()]
            for dm in re_top_decl.finditer(between_key_dv):
                ln = text.count("\n", 0, m_key.end() + dm.start()) + 1
                errors.append(f"{rel}:{ln}: error: Move `{dm.group(0)}` out from between `DependencyKey` and `extension DependencyValues`.")

    # 3. Non-generic @DependencyClient must use `static let testValue = Self(...)` and `static let liveValue`
    if m_iface and m_key and not re_generic_struct.search(text):
        for tm in re_test_var.finditer(text):
            ln = text.count("\n", 0, tm.start()) + 1
            errors.append(f"{rel}:{ln}: error: Use `static let testValue = Self()` instead of `static var testValue`.")
        for tm in re_test_let.finditer(text):
            rhs = tm.group(1).strip()
            if not rhs.startswith("Self("):
                ln = text.count("\n", 0, tm.start()) + 1
                errors.append(f"{rel}:{ln}: error: Use `static let testValue = Self()` instead of `{rhs}`.")
        for lm in re_live_var.finditer(text):
            ln = text.count("\n", 0, lm.start()) + 1
            errors.append(f"{rel}:{ln}: error: Use `static let liveValue = Self(...)` instead of `static var liveValue`.")

if errors:
    for err in errors:
        print(err)
    sys.exit(1)
PY
}

run_swiftlint() {
  if ! command -v swiftlint >/dev/null 2>&1; then
    echo "warning: \`swiftlint\` command not found - See https://github.com/realm/SwiftLint#installation for installation instructions."
    return 0
  fi

  local i=0

  while IFS= read -r -d '' file; do
    export "SCRIPT_INPUT_FILE_${i}=$PWD/$file"
    i=$((i + 1))
  done < <(git ls-files -z '*.swift')

  export SCRIPT_INPUT_FILE_COUNT="$i"
  echo "Running swiftlint..."
  swiftlint lint --progress --config "$SWIFTLINT_CONFIG_PATH" --use-script-input-files
  check_dependencies
}

run_swiftformat() {
  if ! command -v swiftformat >/dev/null 2>&1; then
    echo "warning: \`swiftformat\` command not found - See https://github.com/nicklockwood/SwiftFormat#installation for installation instructions."
    return 0
  fi

  if ! swiftformat --rules | grep -q "redundantSwiftTestingSuite"; then
    echo "error: installed swiftformat ($(swiftformat --version)) does not support rule 'redundantSwiftTestingSuite' in $SWIFTFORMAT_CONFIG_PATH."
    echo "error: upgrade swiftformat to a newer version, then rerun with --fix."
    return 1
  fi

  echo "Running swiftformat..."
  swiftformat . --config "$SWIFTFORMAT_CONFIG_PATH"
}

if [[ "$#" -gt 1 ]]; then
  echo "error: unsupported arguments."
  echo "usage: $0 [--fix]"
  exit 1
fi

case "${1:-}" in
  "")
    run_swiftlint
    ;;
  "--fix")
    run_swiftformat
    run_swiftlint
    ;;
  *)
    echo "error: unsupported argument: ${1}"
    echo "usage: $0 [--fix]"
    exit 1
    ;;
esac
