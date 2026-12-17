#!/bin/zsh
# Certificate-backed signing preserves Noch's macOS privacy identity across updates.
set -eu
project_dir="${0:A:h:h}"
: "${NOCH_SIGNING_IDENTITY:?Set NOCH_SIGNING_IDENTITY to your signing certificate name or SHA-1.}"
[[ "$NOCH_SIGNING_IDENTITY" != "-" ]] || { print -u2 'A certificate-backed signing identity is required.'; exit 1; }
output_path="${1:-$project_dir/dist/Noch.dmg}"
output_path="${output_path:a}"
[[ ! -e "$output_path" ]] || { print -u2 "Output already exists: $output_path"; exit 1; }
package_dir="$(mktemp -d /tmp/noch-package.XXXXXX)"
trap 'rm -rf "$package_dir"' EXIT
build_dir="${NOCH_BUILD_DIR:-$package_dir/build}"
xcodebuild -project "$project_dir/Noch.xcodeproj" -scheme Noch -configuration Release \
    -derivedDataPath "$build_dir" -destination 'generic/platform=macOS' \
    'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual \
    "CODE_SIGN_IDENTITY=$NOCH_SIGNING_IDENTITY" "DEVELOPMENT_TEAM=${NOCH_DEVELOPMENT_TEAM:-232C7N3DDY}" build
app_path="$build_dir/Build/Products/Release/Noch.app"
codesign --verify --deep --strict "$app_path"
signature_info="$(codesign -dv "$app_path" 2>&1)"
[[ "$signature_info" != *'Signature=adhoc'* && "$signature_info" != *'TeamIdentifier=not set'* ]] || { print -u2 'App must be certificate-signed.'; exit 1; }
python3 "$project_dir/Tests/built-app-checks.py" "$app_path"
for binary in "$app_path/Contents/MacOS/Noch" \
              "$app_path/Contents/PlugIns/NochWidget.appex/Contents/MacOS/NochWidget" \
              "$app_path/Contents/Frameworks/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" \
              "$app_path/Contents/Helpers/nochy-host"; do
    architectures=" $(lipo -archs "$binary") "
    [[ "$architectures" == *" arm64 "* && "$architectures" == *" x86_64 "* ]] || { print -u2 "Missing universal slice: $binary ($architectures)"; exit 1; }
done
mkdir -p "${output_path:h}" "$package_dir/staging"
ditto "$app_path" "$package_dir/staging/Noch.app"
ln -s /Applications "$package_dir/staging/Applications"
hdiutil create -volname Noch -srcfolder "$package_dir/staging" -format UDZO "$output_path"
hdiutil verify "$output_path"
(cd "${output_path:h}" && shasum -a 256 "${output_path:t}") > "$output_path.sha256"
print "Created $output_path"
print 'Notarization is separate; this script does not notarize.'
