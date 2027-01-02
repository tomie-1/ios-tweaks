set -euo pipefail
version=1.0.0
pkg=com.tomie.notify
root=$(mktemp -d)
app=$root/Applications/Notify.app
mkdir -p "$app" "$root/DEBIAN"
xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -fobjc-arc -Os -Wall -framework Foundation -framework UIKit main.m -o "$app/Notify"
ldid -Sentitlements.plist "$app/Notify"
cp Info.plist "$app/"
plutil -replace CFBundleVersion -string "$version" "$app/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Info.plist"
python3 icon.py "$app"
cat > "$root/DEBIAN/control" <<END
Package: $pkg
Name: 通知管理
Version: $version
Architecture: iphoneos-arm64e
Maintainer: tomie
Section: Utilities
Depends: firmware (>= 15.0), uikittools
Description: Manage per-app notification permissions on RootHide.
END
printf '#!/bin/sh\nexec /usr/bin/uicache -p /Applications/Notify.app\n' > "$root/DEBIAN/postinst"
printf '#!/bin/sh\nif [ "$1" = remove ]; then /usr/bin/uicache -u /Applications/Notify.app; fi\n' > "$root/DEBIAN/prerm"
chmod 755 "$root" "$root"/DEBIAN/{postinst,prerm}
COPYFILE_DISABLE=1 dpkg-deb -Zxz --root-owner-group -b "$root" "${pkg}_${version}_iphoneos-arm64e.deb"
