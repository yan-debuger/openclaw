#!/bin/bash
# Grant microphone and speech access on the disposable runner (SIP is off on hosted images).
set -uo pipefail
now=$(date +%s)
clients=(
  /usr/local/opt/runner/provisioner/provisioner
  /opt/runner/provisioner/provisioner
  /bin/bash /bin/zsh /bin/sh
  /usr/bin/swift /usr/bin/xcrun
  "$(xcrun --find swift 2>/dev/null)"
  "$(xcrun --find swiftpm-testing-helper 2>/dev/null)"
  "$(xcrun --find xctest 2>/dev/null)"
  /Users/runner/work/_temp
)
for db in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do
  echo "== $db"
  sudo sqlite3 "$db" "PRAGMA table_info(access);" | cut -d'|' -f2 | tr '\n' ' '; echo
  for service in kTCCServiceMicrophone kTCCServiceSpeechRecognition; do
    for client in "${clients[@]}"; do
      [[ -z "$client" ]] && continue
      sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags, last_modified) VALUES ('$service', '$client', 1, 2, 4, 1, 0, $now);" \
        || echo "insert failed: $service $client"
    done
  done
  sudo sqlite3 "$db" "SELECT service, client, auth_value FROM access WHERE service IN ('kTCCServiceMicrophone','kTCCServiceSpeechRecognition');"
done
