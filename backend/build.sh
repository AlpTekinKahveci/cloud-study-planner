#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

rm -rf build
mkdir -p build

python3.12 -m pip install \
  --platform manylinux_2_28_x86_64 \
  --platform manylinux_2_34_x86_64 \
  --platform manylinux2014_x86_64 \
  --implementation cp \
  --python-version 3.12 \
  --only-binary=:all: \
  --no-compile \
  --target build \
  -r requirements.txt

cp auth.py handler.py build/

echo "Backend package ready."
