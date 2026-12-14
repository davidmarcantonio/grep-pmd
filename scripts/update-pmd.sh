#!/bin/bash
# Moves grep-pmd to a newer pmd-rs (the PMD reference implementation) and the
# spec samples that ship with it, then checks that everything still passes.
#
#   scripts/update-pmd.sh            # latest commit on pmd-rs main
#   scripts/update-pmd.sh <commit>   # a specific commit
#
# What it does:
#   1. Points the three pmd-rs crates in rust/pmd-ffi/Cargo.toml at the commit.
#   2. Copies the spec samples that pmd-rs carries (spec/samples) into Samples/,
#      so the app's tests run against the samples written for that engine.
#   3. Runs the Rust tests, including the conformance test: every file in
#      Samples/invalid must be reported with the error code it is named after.
#   4. Rebuilds Frameworks/PmdFFI.xcframework.
# Nothing is committed. Review `git diff`, run the app tests, then commit.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CRATE="$ROOT/rust/pmd-ffi"
REPO=https://github.com/portable-markdown/pmd-rs
export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$ROOT/rust/target}"

OLD="$(sed -n 's/^pmd-parser = .*rev = "\([0-9a-f]*\)".*/\1/p' "$CRATE/Cargo.toml")"
NEW="${1:-$(git ls-remote "$REPO" HEAD | cut -f1)}"
[[ "$NEW" =~ ^[0-9a-f]{40}$ ]] || { echo "Not a full commit hash: $NEW" >&2; exit 1; }

if [[ "$OLD" == "$NEW" ]]; then
  echo "Already on pmd-rs $NEW."
else
  echo "pmd-rs: $OLD -> $NEW"
  echo "Changes: $REPO/compare/$OLD...$NEW"
  sed -i '' "s/$OLD/$NEW/g" "$CRATE/Cargo.toml"
fi

cd "$CRATE"
cargo update -p pmd-web -p pmd-parser -p pmd-layout --quiet

# The spec samples inside the pmd-rs checkout that Cargo just fetched.
PARSER="$(cargo metadata --format-version 1 | python3 -c '
import json, sys
for p in json.load(sys.stdin)["packages"]:
    if p["name"] == "pmd-parser":
        print(p["manifest_path"])')"
SPEC="$(cd "$(dirname "$PARSER")/../.." && pwd)/spec"
if [[ -d "$SPEC/samples" ]]; then
  # Keep our own README and licence note; take every sample and the font licence.
  rsync -a --delete --exclude README.md --exclude LICENSE-spec.txt "$SPEC/samples/" "$ROOT/Samples/"
  cp "$SPEC/LICENSE" "$ROOT/Samples/LICENSE-spec.txt"
  grep -m1 -o 'PMD [0-9]*\.[0-9]*' "$SPEC/README.md" | sed 's/^/Spec in pmd-rs: /' || true
else
  echo "warning: no spec/samples in pmd-rs $NEW; Samples/ left as it was" >&2
fi

cargo test --release --quiet
"$ROOT/scripts/build-rust.sh"

echo
echo "Done. Next: run the app tests (xcodebuild test), review git diff, commit."
