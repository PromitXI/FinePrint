#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc Sources/Formatter.swift Sources/Inspection.swift AccessFormatTests.swift Tests.swift -module-cache-path .build/module-cache -o .build/formatter-tests
.build/formatter-tests
