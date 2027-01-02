set -euo pipefail
version=1.0.3
pkg=com.tomie.notify
root=$(mktemp -d)
app=$root/Applications/Notify.app
mkdir -p "$app" "$root/DEBIAN"
clang -fuse-ld=lld -fmodules -target arm64-apple-ios15.0 -isysroot "$TOOLCHAIN_DIR/$SDK_NAME" -fobjc-arc -Os -Wall -framework Foundation -framework UIKit -framework UserNotifications main.m -o "$app/Notify"
"$TOOLCHAIN_DIR/ldid" -Sentitlements.plist "$app/Notify"
python3 - "$version" "$app/Info.plist" <<'PYTHON'
import sys,plistlib
info=plistlib.load(open("Info.plist","rb"))
info["CFBundleVersion"]=info["CFBundleShortVersionString"]=sys.argv[1]
plistlib.dump(info,open(sys.argv[2],"wb"))
PYTHON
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
