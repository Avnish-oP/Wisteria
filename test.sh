#!/bin/zsh
set -eu

cd "${0:A:h}"
mkdir -p build/ModuleCache
swiftc -module-cache-path build/ModuleCache \
    Sources/Work.swift Sources/Planning.swift Sources/Recurrence.swift \
    Tests/WorkflowChecks.swift -o build/WorkflowChecks
build/WorkflowChecks
