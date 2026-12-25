#!/usr/bin/env bash

set -euo pipefail

manifest="${1:-}"
if [[ ! -f "$manifest" ]]; then
  echo "usage: $0 <merged AndroidManifest.xml>" >&2
  exit 64
fi

unwanted=(
  android.permission.ACCESS_BACKGROUND_LOCATION
  android.permission.FOREGROUND_SERVICE
  android.permission.FOREGROUND_SERVICE_LOCATION
  android.permission.WRITE_EXTERNAL_STORAGE
  android.permission.RECEIVE_BOOT_COMPLETED
  android.permission.POST_NOTIFICATIONS
  com.google.android.gms.permission.AD_ID
)
required=(
  android.permission.ACCESS_COARSE_LOCATION
  android.permission.ACCESS_FINE_LOCATION
)

declares() {
  grep -Eq "<uses-permission(-sdk-23)?[[:space:]][^>]*android:name=\"${1//./\\.}\"" "$manifest"
}

failed=0
for permission in "${unwanted[@]}"; do
  if declares "$permission"; then
    echo "release manifest must not declare $permission" >&2
    failed=1
  fi
done
for permission in "${required[@]}"; do
  if ! declares "$permission"; then
    echo "release manifest is missing $permission" >&2
    failed=1
  fi
done

exit "$failed"
