#!/usr/bin/env bash
# Builds the app and installs it on the iPhone.
# Apps signed with a free Apple Account stop opening after 7 days, so --schedule does this by itself.
#
#   ./install-iphone.sh               install now
#   ./install-iphone.sh --if-needed   install only if 4 days or less are left
#   ./install-iphone.sh --schedule    check every hour and at login
#   ./install-iphone.sh --unschedule  stop that and delete the job's copy of the app
set -euo pipefail

APP_ID="com.tuum.trackapp.mobile"
JOB="com.tuum.trackapp.mobile-refresh"
AGENT="$HOME/Library/LaunchAgents/$JOB.plist"
# macOS keeps background jobs out of ~/Documents, so the job has its own copy of the repository.
HOME_DIR="${TRACKAPP_MOBILE_HOME:-$HOME/Library/Application Support/TrackApp Mobile}"
CLONE="$HOME_DIR/TrackApp"
INSTALLED="$HOME_DIR/installed.mobileprovision"
LOG="$HOME_DIR/install.log"
DAY=86400
# Early, because the iPhone can be away and the Mac locked for days.
RENEW_AT=$((4 * DAY))

fail() { echo "ERROR: $*" >&2; exit 1; }

# Seconds until a provisioning profile ends. 0 if there is none.
seconds_left() {
    local date
    [ -f "$1" ] || { echo 0; return; }
    date="$(security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null)" || { echo 0; return; }
    echo $(( $(date -juf "%Y-%m-%dT%H:%M:%SZ" "$date" +%s) - $(date +%s) ))
}

# Tells the user only when the app is about to stop opening.
finish() {
    local status=$?
    [ $status -eq 0 ] && return
    echo "==> Failed at $(date)"
    if [ -f "$INSTALLED" ] && [ "$(seconds_left "$INSTALLED")" -lt $DAY ]; then
        osascript -e 'display notification "Connect the iPhone, then run mobile/install-iphone.sh." with title "TrackApp on the iPhone stops opening soon"' || true
    fi
}

read_settings() {
    [ -f .env.local ] || fail "mobile/.env.local is missing. Copy .env.example and fill it in."
    # shellcheck disable=SC1091
    source .env.local
    [ -n "${APPLE_TEAM_ID:-}" ] || fail "APPLE_TEAM_ID is missing in mobile/.env.local."
    [ -n "${IPHONE_ID:-}" ] || fail "IPHONE_ID is missing in mobile/.env.local."
}

build() {
    xcodebuild -workspace ios/TrackApp.xcworkspace -scheme TrackApp -configuration Release \
        -destination "generic/platform=iOS" -derivedDataPath "$HOME_DIR/build" \
        -allowProvisioningUpdates DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_STYLE=Automatic -quiet
}

# While the screen is locked, macOS doesn't let Xcode read its sign-in, so it can't get a new profile.
is_locked() { [ "$(ioreg -n Root -d1 -a | plutil -extract IOConsoleUsers.0.CGSSessionScreenIsLocked raw - 2>/dev/null)" = true ]; }

# Xcode can reuse a profile that is about to end. Without it, Xcode asks Apple for a new one.
forget_profiles() {
    local profile id
    for profile in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*.mobileprovision; do
        [ -f "$profile" ] || continue
        id="$(security cms -D -i "$profile" 2>/dev/null | plutil -extract Entitlements.application-identifier raw - 2>/dev/null)" || continue
        [ "$id" = "$APPLE_TEAM_ID.$APP_ID" ] && rm "$profile"
    done
    return 0
}

install() {
    local left free app profile
    left="$(seconds_left "$INSTALLED")"
    # Before the log starts, because this runs every hour.
    if [ "${1:-}" = "--if-needed" ]; then
        if [ "$left" -gt $RENEW_AT ]; then
            echo "The installed app opens for $((left / DAY)) more days. Nothing to do."
            return
        elif is_locked; then
            echo "The Mac is locked. Trying again in an hour."
            return
        fi
    fi
    mkdir -p "$HOME_DIR"
    exec > >(tee -a "$LOG") 2>&1
    trap finish EXIT
    echo "==> $(date)"
    read_settings
    # A CocoaPods from Homebrew that isn't linked, because macOS's old Ruby can only install an old one.
    export PATH="/opt/homebrew/opt/cocoapods/bin:$PATH" LANG="${LANG:-en_US.UTF-8}"
    command -v node >/dev/null || fail "Node is not installed."
    free="$(df -g "$HOME" | awk 'NR == 2 { print $4 }')"
    [ "$free" -ge 8 ] || fail "Only $free GB are free. The build needs about 8 GB."
    xcrun devicectl device info details --device "$IPHONE_ID" --timeout 30 >/dev/null 2>&1 \
        || fail "The iPhone can't be reached. Connect it by cable, or put it on the same Wi-Fi and unlock it."

    echo "==> Building"
    if [ "$PWD" = "$CLONE/mobile" ]; then
        git pull --ff-only -q || echo "No new version could be loaded. Building the last one."
        npm ci --no-audit --no-fund
    elif [ ! -d node_modules ]; then
        npm ci --no-audit --no-fund
    fi
    CI=1 npx expo prebuild -p ios
    [ "$left" -gt $RENEW_AT ] || forget_profiles
    build
    app="$HOME_DIR/build/Build/Products/Release-iphoneos/TrackApp.app"
    profile="$app/embedded.mobileprovision"
    [ "$left" -gt $RENEW_AT ] || [ "$(seconds_left "$profile")" -gt $RENEW_AT ] || fail "Xcode didn't get a new provisioning profile."

    echo "==> Installing"
    xcrun devicectl device install app --device "$IPHONE_ID" "$app"
    # Only now, so a build that was never installed doesn't count.
    cp "$profile" "$INSTALLED"
    echo "==> Done. The app opens for $(($(seconds_left "$INSTALLED") / DAY)) more days."
}

schedule() {
    local node
    read_settings
    node="$(node -p process.execPath)" || fail "Node is not installed."
    mkdir -p "$HOME_DIR" "$(dirname "$AGENT")"
    [ -d "$CLONE" ] || git clone -q "$(git remote get-url origin | sed 's#^git@github.com:#https://github.com/#')" "$CLONE"
    [ -f "$CLONE/mobile/install-iphone.sh" ] || fail "The main branch doesn't have this script yet."
    install_settings
    sed -e "s#__SCRIPT__#$CLONE/mobile/install-iphone.sh#" -e "s#__PATH__#$(dirname "$node"):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin#" \
        "$JOB.plist" > "$AGENT"
    launchctl bootout "gui/$(id -u)/$JOB" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$AGENT"
    echo "Scheduled. Log: $LOG"
}

install_settings() { (umask 077; cp .env.local "$CLONE/mobile/.env.local"); }

unschedule() {
    launchctl bootout "gui/$(id -u)/$JOB" 2>/dev/null || true
    rm -f "$AGENT"
    rm -rf "$CLONE" "$HOME_DIR/build"
    echo "Removed. The app on the iPhone stays until it expires."
}

main() {
    cd "$(dirname "$0")"
    case "${1:-}" in
        "" | --if-needed) install "${1:-}" ;;
        --schedule) schedule ;;
        --unschedule) unschedule ;;
        *) sed -n '2,8p' install-iphone.sh; exit 2 ;;
    esac
}

# On one line, because pulling a new version can replace this file while it runs.
main "$@"; exit
