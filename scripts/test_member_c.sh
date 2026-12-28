#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
app=LibraryManagement/LibraryManagement
sources=("$app"/MemberC/Core/*.swift "$app"/MemberC/Services/*.swift)
swiftc -swift-version 5 -parse-as-library "${sources[@]}" tests/MemberC/{BusinessTests,MCAuthService,MCLoanClosingService,MCSampleData,MemoryStore}.swift -o "$out/suite"
"$out/suite"
swiftc -swift-version 5 -parse-as-library "${sources[@]}" "$app"/MemberB/{LoanCommands,Models}.swift tests/MemberC/Integration.swift -o "$out/bridge"
"$out/bridge" > "$out/trace.json"
echo "Swift bridge passed"
if [ "${1:-}" = "--emulator" ]; then
  export MEMBER_C_TRACE="$out/trace.json"
  node_modules/.bin/firebase emulators:exec --only auth,firestore --project demo-library-v21 "node --test --test-concurrency=1 tests/access_limits.mjs tests/firestore_rules.mjs tests/auth_demo.mjs tests/registration.mjs tests/member_c.mjs"
fi
