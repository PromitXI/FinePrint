#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-build}"
mkdir -p "$destination/FinePrint.app/Contents/MacOS" "$destination/FinePrint.app/Contents/Resources" .build
swiftc Sources/Formatter.swift Sources/Inspection.swift Sources/Design.swift Sources/Editor.swift Sources/Views.swift Sources/Tree.swift Sources/App.swift -O -target arm64-apple-macosx13.0 -framework AppKit -framework SwiftUI -module-cache-path .build/module-cache -o .build/FinePrint-arm64
swiftc Sources/Formatter.swift Sources/Inspection.swift Sources/Design.swift Sources/Editor.swift Sources/Views.swift Sources/Tree.swift Sources/App.swift -O -target x86_64-apple-macosx13.0 -framework AppKit -framework SwiftUI -module-cache-path .build/module-cache -o .build/FinePrint-x86_64
lipo -create .build/FinePrint-arm64 .build/FinePrint-x86_64 -output "$destination/FinePrint.app/Contents/MacOS/FinePrint"
cp Info.plist "$destination/FinePrint.app/Contents/Info.plist"
cp AppIcon.icns "$destination/FinePrint.app/Contents/Resources/AppIcon.icns"
xattr -cr "$destination/FinePrint.app"
codesign --force --sign - "$destination/FinePrint.app"
echo "Built $destination/FinePrint.app"
