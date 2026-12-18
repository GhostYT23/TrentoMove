"""Validate the actual release archives against the checked-out source tree."""
import hashlib
from pathlib import Path
import plistlib
import sys
import zipfile


def check(directory, sdk, suffix, prefix):
    archives = list(directory.glob(f"TrentoMove-*-{suffix}"))
    if len(archives) != 1:
        raise ValueError(f"Expected a single {suffix} archive")
    path = archives[0]
    root = prefix + "TrentoMove.app/"
    with zipfile.ZipFile(path) as archive:
        if archive.testzip() is not None:
            raise ValueError(f"CRC mismatch in {path}")
        info = plistlib.loads(archive.read(root + "Info.plist"))
        version = info["CFBundleShortVersionString"]
        build = info["CFBundleVersion"]
        if path.name != f"TrentoMove-{version}-{suffix}" or info["DTPlatformName"] != sdk:
            raise ValueError(f"Incorrect package name or platform for {path}")
        for source in ("App/Resources/urban-seed.zip", "LICENSE", "Docs/ZIPFoundation-LICENSE.txt"):
            if archive.read(root + Path(source).name) != Path(source).read_bytes():
                raise ValueError(f"Unexpected {source} in {path}")
        for name in (info["CFBundleExecutable"], "Assets.car", "PrivacyInfo.xcprivacy"):
            if archive.getinfo(root + name).file_size == 0:
                raise ValueError(f"Empty {name} in {path}")
        if any(f.endswith(("/realtime.json", "/embedded.mobileprovision")) for f in archive.namelist()):
            raise ValueError(f"Unexpected local settings or provisioning profile in {path}")
        print(path.name, sdk, version, build, hashlib.sha256(path.read_bytes()).hexdigest())
        return version, build, info["CFBundleIdentifier"], info["MinimumOSVersion"]


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    device = check(directory, "iphoneos", "unsigned.ipa", "Payload/")
    simulator = check(directory, "iphonesimulator", "simulator.zip", "")
    if simulator != device:
        raise ValueError("Bundle metadata differs between builds")
