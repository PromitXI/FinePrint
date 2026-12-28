#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc -D FINEPRINT_UI_TEST Sources/Formatter.swift Sources/Inspection.swift Sources/Design.swift Sources/Editor.swift Sources/Views.swift Sources/Tree.swift Sources/App.swift TreeModelTests.swift UIIntegrationTests.swift -framework AppKit -framework SwiftUI -target arm64-apple-macosx13.0 -module-cache-path .build/module-cache -o .build/FinePrint-ui-tests
report_directory="${FINEPRINT_UI_TEST_OUTPUT:-${TMPDIR:-/tmp}/FinePrint-UI-Checks}"
FINEPRINT_UI_TEST_OUTPUT="$report_directory" .build/FinePrint-ui-tests
cat "$report_directory/fineprint-ui-check.txt"
