#!/usr/bin/env bash
# Boots a simulator for the UI tests with iOS's "Save Password?" question switched off. iOS asks it some seconds after a
# sign-in with a password, over the app, and while it shows a test can neither read nor tap what is under it.
#   scripts/prepare-simulator.sh <udid>
# The setting stays on that simulator. "Erase All Content and Settings" brings the question back.
set -euo pipefail
udid=${1:?usage: $0 <udid>}

data=$(xcrun simctl list devices --json | python3 -Ic '
import json, sys
print(next(d["dataPath"] for l in json.load(sys.stdin)["devices"].values() for d in l if d["udid"] == sys.argv[1]))' "$udid")

# With "off" it writes the setting, and with "check" it fails unless iOS still has it.
question() {
    python3 -I - "$1" "$data" <<'PY'
import os, plistlib, sys
mode, data = sys.argv[1:]
profiles = "Containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles"
for name in (f"{profiles}/UserSettings.plist", "Library/UserConfigurationProfiles/EffectiveUserSettings.plist",
             "Library/UserConfigurationProfiles/PublicInfo/PublicEffectiveUserSettings.plist"):
    path = os.path.join(data, name)
    if not os.path.exists(path):
        sys.exit(f"this iOS has no {name}: find where it keeps the AutoFill setting now")
    with open(path, "rb") as f:
        settings = plistlib.load(f)
    setting = settings.setdefault("restrictedBool", {}).setdefault("allowPasswordAutoFill", {})
    if mode == "off":
        setting["value"] = False
        with open(path, "wb") as f:
            plistlib.dump(settings, f, fmt=plistlib.FMT_BINARY)
    elif setting.get("value") is not False:
        sys.exit(f"iOS did not keep the AutoFill setting in {name}")
PY
}

# The first boot makes the files, and iOS reads them when it starts.
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl shutdown "$udid"
question off
xcrun simctl bootstatus "$udid" -b >/dev/null
question check
echo "simulator $udid is ready, and does not ask to save passwords"
