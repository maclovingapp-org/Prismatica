#!/usr/bin/env bash
# Development helper: sends a QA command to a running DEBUG build of Prismatica.
#   ./script/qa.sh "generate"      ./script/qa.sh "dump /tmp/state.json"
set -euo pipefail
swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.macloving.prismatica.qa"), object: CommandLine.arguments[1], userInfo: nil, deliverImmediately: true)' "$1"
