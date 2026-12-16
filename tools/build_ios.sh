#!/usr/bin/env bash
# macOS release build for iOS. Default: unsigned IPA (no Apple account needed).
# Pass --signed with an Apple Team ID to archive and export a signed IPA.
# Run on macOS with full Xcode and the Godot 4.7.2 export templates installed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/ios"
APP_NAME="TunShiTianDi"
SCHEME="TunShiTianDi"
CONFIGURATION="Release"
GODOT_PATH="${GODOT:-}"
SIGNED=0
DEBUG_BUILD=0
EXPORT_METHOD="${IOS_EXPORT_METHOD:-development}"
TEAM_ID="${IOS_TEAM_ID:-}"
SIGNING_STYLE="${IOS_SIGNING_STYLE:-automatic}"
PROFILE_SPECIFIER="${IOS_PROVISIONING_PROFILE_SPECIFIER:-}"
PROFILE_UUID="${IOS_PROVISIONING_PROFILE_UUID:-}"
SIGN_IDENTITY="${IOS_CODE_SIGN_IDENTITY:-Apple Distribution}"
AUTH_KEY_PATH="${IOS_AUTH_KEY_PATH:-}"
AUTH_KEY_ID="${IOS_AUTH_KEY_ID:-}"
AUTH_KEY_ISSUER_ID="${IOS_AUTH_KEY_ISSUER_ID:-}"

usage() {
	cat <<'EOF'
Build an iOS IPA for TunShiTianDi with Godot 4.7.2 and Xcode (macOS only).

Usage: bash tools/build_ios.sh [options]

  --signed              Build a signed IPA. Needs --team (or IOS_TEAM_ID) and
                        signing credentials in the keychain or a profile.
  --unsigned            Build an unsigned IPA for re-signing tools (default).
  --debug               Use the Debug configuration and Godot debug export.
  --method NAME         Signed export method: development (default), ad-hoc,
                        app-store or enterprise.
  --team ID             Apple Team ID (10 characters), overrides IOS_TEAM_ID.
  --profile SPECIFIER   Provisioning profile name; switches to manual signing.
  --identity NAME       Signing identity for manual signing
                        (default: "Apple Distribution").
  --godot PATH          Godot 4.7.2 binary or Godot.app bundle, overrides GODOT.
  -h, --help            Show this help.

Environment: GODOT, IOS_TEAM_ID, IOS_EXPORT_METHOD, IOS_SIGNING_STYLE
(automatic or manual), IOS_PROVISIONING_PROFILE_SPECIFIER,
IOS_PROVISIONING_PROFILE_UUID, IOS_CODE_SIGN_IDENTITY, IOS_AUTH_KEY_PATH,
IOS_AUTH_KEY_ID, IOS_AUTH_KEY_ISSUER_ID.

Outputs: build/ios/TunShiTianDi-HD2D-v<version>-iOS[-unsigned].ipa and .sha256
EOF
}

fail() {
	echo "error: $*" >&2
	exit 1
}

xml_escape() {
	printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

while [ $# -gt 0 ]; do
	case "$1" in
		--signed) SIGNED=1 ;;
		--unsigned) SIGNED=0 ;;
		--debug) DEBUG_BUILD=1 ;;
		--method)
			[ $# -ge 2 ] || fail "--method needs a value"
			EXPORT_METHOD="$2"
			shift
			;;
		--method=*) EXPORT_METHOD="${1#*=}" ;;
		--team)
			[ $# -ge 2 ] || fail "--team needs a value"
			TEAM_ID="$2"
			shift
			;;
		--team=*) TEAM_ID="${1#*=}" ;;
		--profile)
			[ $# -ge 2 ] || fail "--profile needs a value"
			PROFILE_SPECIFIER="$2"
			SIGNING_STYLE="manual"
			shift
			;;
		--profile=*)
			PROFILE_SPECIFIER="${1#*=}"
			SIGNING_STYLE="manual"
			;;
		--identity)
			[ $# -ge 2 ] || fail "--identity needs a value"
			SIGN_IDENTITY="$2"
			SIGNING_STYLE="manual"
			shift
			;;
		--identity=*)
			SIGN_IDENTITY="${1#*=}"
			SIGNING_STYLE="manual"
			;;
		--godot)
			[ $# -ge 2 ] || fail "--godot needs a value"
			GODOT_PATH="$2"
			shift
			;;
		--godot=*) GODOT_PATH="${1#*=}" ;;
		-h|--help)
			usage
			exit 0
			;;
		*) fail "unknown option: $1 (try --help)" ;;
	esac
	shift
done

# A profile name or UUID only makes sense with manual signing.
if [ -n "$PROFILE_SPECIFIER" ] || [ -n "$PROFILE_UUID" ]; then
	SIGNING_STYLE="manual"
fi

[ "$(uname -s)" = "Darwin" ] || fail "IPA builds need macOS with Xcode. On Windows or Linux use the GitHub Actions workflow .github/workflows/build-ios.yml."
command -v xcodebuild >/dev/null 2>&1 || fail "xcodebuild not found. Install Xcode and run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
DEVELOPER_DIR="$(xcode-select -p 2>/dev/null || true)"
case "$DEVELOPER_DIR" in
	*.app/Contents/Developer) ;;
	*) fail "xcode-select points to '$DEVELOPER_DIR'. Install full Xcode and run: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" ;;
esac
xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1 || fail "The iOS SDK is missing. Install the iOS platform in Xcode Settings > Components."

if [ -z "$GODOT_PATH" ]; then
	GODOT_PATH="godot"
fi
if [ -d "$GODOT_PATH" ] && [ -x "$GODOT_PATH/Contents/MacOS/Godot" ]; then
	GODOT_PATH="$GODOT_PATH/Contents/MacOS/Godot"
fi
if [ ! -x "$GODOT_PATH" ]; then
	if command -v "$GODOT_PATH" >/dev/null 2>&1; then
		GODOT_PATH="$(command -v "$GODOT_PATH")"
	else
		fail "Godot 4.7.2 not found: $GODOT_PATH (pass --godot /Applications/Godot.app)"
	fi
fi
GODOT_VERSION="$("$GODOT_PATH" --version 2>/dev/null | head -n 1 | tr -d '\r')"
case "$GODOT_VERSION" in
	4.7.2.*) ;;
	*) fail "Godot 4.7.2 is required, got '$GODOT_VERSION'." ;;
esac
# --version prints e.g. "4.7.2.stable.official.69c5b8e2c"; Godot looks up export
# templates in "<major>.<minor>[.<patch>].<status>", here "4.7.2.stable".
TEMPLATE_VERSION="$(printf '%s' "$GODOT_VERSION" | sed -E 's/^([0-9]+\.[0-9]+(\.[0-9]+)?\.[A-Za-z0-9_]+).*/\1/')"
TEMPLATE_ZIP="$HOME/Library/Application Support/Godot/export_templates/$TEMPLATE_VERSION/ios.zip"
if [ ! -f "$TEMPLATE_ZIP" ]; then
	fail "Missing iOS export template: $TEMPLATE_ZIP. Install the 4.7.2 export templates in Godot (Editor > Manage Export Templates)."
fi

VERSION="$(sed -n 's/^config\/version="\([^"]*\)".*/\1/p' "$ROOT/project.godot" | head -n 1)"
BUNDLE_ID="$(sed -n 's/^application\/bundle_identifier="\([^"]*\)".*/\1/p' "$ROOT/export_presets.cfg" | head -n 1)"
BUILD_NUMBER="$(sed -n 's/^application\/version="\([^"]*\)".*/\1/p' "$ROOT/export_presets.cfg" | head -n 1)"
[ -n "$VERSION" ] || fail "Cannot read config/version from project.godot"
[ -n "$BUNDLE_ID" ] || fail "Cannot read application/bundle_identifier from export_presets.cfg"
[ -n "$BUILD_NUMBER" ] || fail "Cannot read application/version from export_presets.cfg"

if [ -n "$AUTH_KEY_PATH" ]; then
	[ -n "$AUTH_KEY_ID" ] && [ -n "$AUTH_KEY_ISSUER_ID" ] || fail "IOS_AUTH_KEY_PATH also needs IOS_AUTH_KEY_ID and IOS_AUTH_KEY_ISSUER_ID."
	AUTH_KEY_PATH="$(cd "$(dirname "$AUTH_KEY_PATH")" && pwd)/$(basename "$AUTH_KEY_PATH")"
fi

if [ "$SIGNED" -eq 1 ]; then
	[ -n "$TEAM_ID" ] || fail "Signed builds need an Apple Team ID: pass --team or set IOS_TEAM_ID."
	[ "$TEAM_ID" != "XXXXXXXXXX" ] || fail "Replace the placeholder Team ID with your real Apple Team ID."
	case "$EXPORT_METHOD" in
		development|ad-hoc|app-store|enterprise) ;;
		*) fail "--method must be development, ad-hoc, app-store or enterprise." ;;
	esac
	case "$SIGNING_STYLE" in
		automatic|manual) ;;
		*) fail "IOS_SIGNING_STYLE must be automatic or manual." ;;
	esac
	if [ "$SIGNING_STYLE" = "manual" ] && [ -z "$PROFILE_SPECIFIER" ] && [ -z "$PROFILE_UUID" ]; then
		fail "Manual signing needs --profile SPECIFIER (or IOS_PROVISIONING_PROFILE_SPECIFIER / IOS_PROVISIONING_PROFILE_UUID)."
	fi
fi

SUFFIX=""
if [ "$DEBUG_BUILD" -eq 1 ]; then
	CONFIGURATION="Debug"
	SUFFIX="-debug"
fi
if [ "$SIGNED" -eq 1 ]; then
	IPA_NAME="${APP_NAME}-HD2D-v${VERSION}-iOS${SUFFIX}.ipa"
else
	IPA_NAME="${APP_NAME}-HD2D-v${VERSION}-iOS-unsigned${SUFFIX}.ipa"
fi

mkdir -p "$OUT"
rm -f "$OUT/$IPA_NAME" "$OUT/$IPA_NAME.sha256"
XCODE_DIR="$OUT/xcode"
ARCHIVE="$OUT/$APP_NAME.xcarchive"
rm -rf "$XCODE_DIR" "$ARCHIVE" "$OUT/export" "$OUT/ipa-stage" "$OUT/ExportOptions.plist"
mkdir -p "$XCODE_DIR"

echo "==> Importing project resources"
if ! "$GODOT_PATH" --headless --path "$ROOT" --import > "$OUT/import.log" 2>&1; then
	tail -n 30 "$OUT/import.log" >&2
	fail "Godot import failed. See $OUT/import.log"
fi

echo "==> Exporting the Xcode project"
EXPORT_FLAG="--export-release"
if [ "$DEBUG_BUILD" -eq 1 ]; then
	EXPORT_FLAG="--export-debug"
fi
if ! "$GODOT_PATH" --headless --path "$ROOT" "$EXPORT_FLAG" "iOS" "$XCODE_DIR/$APP_NAME.ipa" > "$OUT/export.log" 2>&1; then
	tail -n 40 "$OUT/export.log" >&2
	fail "Godot iOS export failed. See $OUT/export.log, the iOS preset and the 4.7.2 export templates."
fi
if grep -q "SCRIPT ERROR" "$OUT/export.log"; then
	tail -n 40 "$OUT/export.log" >&2
	fail "Godot reported script errors during the iOS export. See $OUT/export.log"
fi
if [ ! -d "$XCODE_DIR/$APP_NAME.xcodeproj" ] || [ ! -f "$XCODE_DIR/$APP_NAME.pck" ]; then
	tail -n 40 "$OUT/export.log" >&2
	fail "Godot did not produce $APP_NAME.xcodeproj and $APP_NAME.pck. Keep application/export_project_only=true in the iOS preset."
fi

OPTS=(-project "$XCODE_DIR/$APP_NAME.xcodeproj" -scheme "$SCHEME" -configuration "$CONFIGURATION" -sdk iphoneos -destination "generic/platform=iOS" -archivePath "$ARCHIVE")
SETTINGS=()
if [ "$SIGNED" -eq 1 ]; then
	echo "==> Archiving with $SIGNING_STYLE signing (team $TEAM_ID, $EXPORT_METHOD)"
	if [ "$SIGNING_STYLE" = "manual" ]; then
		SETTINGS+=(CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_IDENTITY="$SIGN_IDENTITY")
		if [ -n "$PROFILE_SPECIFIER" ]; then
			SETTINGS+=(PROVISIONING_PROFILE_SPECIFIER="$PROFILE_SPECIFIER")
		fi
		if [ -n "$PROFILE_UUID" ]; then
			SETTINGS+=(PROVISIONING_PROFILE="$PROFILE_UUID")
		fi
	else
		OPTS+=(-allowProvisioningUpdates)
		SETTINGS+=(CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$TEAM_ID")
	fi
	if [ -n "$AUTH_KEY_PATH" ]; then
		OPTS+=(-authenticationKeyPath "$AUTH_KEY_PATH" -authenticationKeyID "$AUTH_KEY_ID" -authenticationKeyIssuerID "$AUTH_KEY_ISSUER_ID")
	fi
else
	echo "==> Archiving unsigned (no Apple account needed)"
	SETTINGS+=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="")
fi
if ! xcodebuild "${OPTS[@]}" archive "${SETTINGS[@]}" > "$OUT/archive.log" 2>&1; then
	tail -n 40 "$OUT/archive.log" >&2
	fail "xcodebuild archive failed. See $OUT/archive.log"
fi

APP="$ARCHIVE/Products/Applications/$APP_NAME.app"
if [ ! -d "$APP" ] || [ ! -x "$APP/$APP_NAME" ]; then
	fail "The archive does not contain $APP_NAME.app."
fi
APP_BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")"
APP_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist")"
[ "$APP_BUNDLE_ID" = "$BUNDLE_ID" ] || fail "Unexpected bundle identifier: $APP_BUNDLE_ID"
[ "$APP_VERSION" = "$VERSION" ] || fail "Unexpected app version: $APP_VERSION (expected $VERSION)"
[ "$APP_BUILD" = "$BUILD_NUMBER" ] || fail "Unexpected build number: $APP_BUILD (expected $BUILD_NUMBER)"
[ -f "$APP/$APP_NAME.pck" ] || fail "Game data $APP_NAME.pck is missing from the app bundle."
case "$(lipo -archs "$APP/$APP_NAME" 2>/dev/null)" in
	*arm64*) ;;
	*) fail "The app binary does not contain arm64." ;;
esac

if [ "$SIGNED" -eq 1 ]; then
	[ -f "$APP/_CodeSignature/CodeResources" ] || fail "The archive is not signed. Check the signing identity and provisioning profile."
	codesign --verify --deep --strict "$APP" >/dev/null 2>&1 || fail "codesign verification failed for $APP."

	EXPORT_PLIST="$OUT/ExportOptions.plist"
	TEAM_XML="$(xml_escape "$TEAM_ID")"
	BUNDLE_XML="$(xml_escape "$BUNDLE_ID")"
	METHOD_XML="$(xml_escape "$EXPORT_METHOD")"
	STYLE_XML="$(xml_escape "$SIGNING_STYLE")"
	{
		cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>destination</key>
	<string>export</string>
	<key>method</key>
	<string>$METHOD_XML</string>
	<key>teamID</key>
	<string>$TEAM_XML</string>
	<key>signingStyle</key>
	<string>$STYLE_XML</string>
	<key>compileBitcode</key>
	<false/>
	<key>stripSwiftSymbols</key>
	<true/>
EOF
		if [ "$SIGNING_STYLE" = "manual" ]; then
			PROFILE_XML="$(xml_escape "${PROFILE_SPECIFIER:-$PROFILE_UUID}")"
			cat <<EOF
	<key>provisioningProfiles</key>
	<dict>
		<key>$BUNDLE_XML</key>
		<string>$PROFILE_XML</string>
	</dict>
EOF
		fi
		cat <<'EOF'
</dict>
</plist>
EOF
	} > "$EXPORT_PLIST"

	EXPORT_ARGS=(-exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$EXPORT_PLIST" -exportPath "$OUT/export")
	if [ "$SIGNING_STYLE" = "automatic" ]; then
		EXPORT_ARGS+=(-allowProvisioningUpdates)
	fi
	if [ -n "$AUTH_KEY_PATH" ]; then
		EXPORT_ARGS+=(-authenticationKeyPath "$AUTH_KEY_PATH" -authenticationKeyID "$AUTH_KEY_ID" -authenticationKeyIssuerID "$AUTH_KEY_ISSUER_ID")
	fi
	mkdir -p "$OUT/export"
	echo "==> Exporting the signed IPA"
	if ! xcodebuild "${EXPORT_ARGS[@]}" > "$OUT/export-ipa.log" 2>&1; then
		tail -n 40 "$OUT/export-ipa.log" >&2
		fail "xcodebuild -exportArchive failed. See $OUT/export-ipa.log"
	fi
	[ -f "$OUT/export/$APP_NAME.ipa" ] || fail "xcodebuild did not produce $APP_NAME.ipa in $OUT/export."
	mv "$OUT/export/$APP_NAME.ipa" "$OUT/$IPA_NAME"
else
	echo "==> Packaging the unsigned IPA"
	STAGE="$OUT/ipa-stage"
	mkdir -p "$STAGE/Payload"
	cp -R "$APP" "$STAGE/Payload/$APP_NAME.app"
	( cd "$STAGE" && /usr/bin/zip -qry "$OUT/$IPA_NAME" Payload )
	rm -rf "$STAGE"
fi

unzip -l "$OUT/$IPA_NAME" | grep -q "Payload/$APP_NAME.app/$APP_NAME" || fail "The IPA does not contain Payload/$APP_NAME.app/$APP_NAME."
HASH="$(cd "$OUT" && shasum -a 256 "$IPA_NAME" | awk '{print $1}')"
printf '%s  %s\n' "$HASH" "$IPA_NAME" > "$OUT/$IPA_NAME.sha256"

echo "Verified $OUT/$IPA_NAME"
echo "SHA-256 $HASH"
if [ "$SIGNED" -eq 0 ]; then
	echo "This IPA is unsigned. Re-sign it with your own certificate (Sideloadly, AltStore, etc.) before installing."
fi
