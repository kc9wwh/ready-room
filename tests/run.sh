#!/bin/bash
# Builds the Foundation-only task code with the tests into a small executable and runs it.
# The app has no test target (install.sh is one swiftc call), so this is the test suite.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-name TodoTests \
  Sources/TodoModel.swift Sources/TodoGeometry.swift Sources/TodoFile.swift Sources/TodoStore.swift Sources/TodoEditor.swift \
  tests/*.swift -o build/todo-tests
build/todo-tests
