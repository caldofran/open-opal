# F0-10 · Reproducing the static inventory

This is the read-only method for [the Composer report](F0-10.md). Run locally on the reference installation with Python 3.9+ and Apple developer tools. No app launch, service lookup, hardware enumeration, registration, authorization check or network access is needed. Stop on denied access. An inaccessible location leaves coverage unknown. Never change permissions to fill a row.

1. Record OS, architecture and SDK using `rtk sw_vers -productVersion`, `rtk uname -m` and `rtk xcrun --show-sdk-version`. For the interpretation of input activity in #37, read the Process class comments for `kAudioProcessPropertyDevices` and `kAudioProcessPropertyIsRunningInput` in the SDK's CoreAudio framework header `AudioHardware.h`. No Core Audio calls are involved.
2. Run the block below from the repository root. It summarizes a known layout. Check for additional nested bundles by name locally when the version changes. Use the native arm64 load list, excluding Swift overlays. The filter deliberately omits unrelated dependencies. The entitlement reader uses the default display format of `codesign` on this system. If it differs, review the key names locally before interpreting an empty result.
3. Compare only roles, versions, declaration keys, boolean flags and match results. Keep full paths, identifiers, entitlement values, service names, identity data, errors and command output local. A declared target may be absent from this view. A present target may be disabled. No signature trust decision follows from displaying metadata.

```sh
rtk python3 - <<'PY'
from pathlib import Path
import plistlib
import re
import subprocess

root = Path("/Applications/Opal Composer.app/Contents")
lib = Path("/Library")
setup = root / "MacOS/Opal Camera Setup.app/Contents"
dal = lib / "CoreMediaIO/Plug-Ins/DAL/OpalVirtualCamera.plugin/Contents"

def plist(path):
    return plistlib.loads(path.read_bytes())

def inspect(role, executable):
    def read(*args):
        return subprocess.run([*args, str(executable)], check=True,
                              capture_output=True, text=True).stdout
    ent = read("codesign", "-d", "--entitlements", "-")
    keys = re.findall(r"\[Key\] (\S+)", ent)
    flags = re.findall(r"\[Key\] (\S+)\s+\[Value\]\s+\[Bool\] true", ent)
    deps = read("otool", "-arch", "arm64", "-L").splitlines()[1:]
    names = {Path(line.strip().split(" (")[0]).name for line in deps}
    selected = set("AVFoundation AVFAudio CoreAudio CoreMediaIO CoreML IOKit Metal Vision "
                   "ServiceManagement SystemExtensions Sparkle libusb-1.0.0.dylib "
                   "libdepthai-core.dylib".split())
    print(role, "keys", sorted(keys), "enabled flags", sorted(flags), "links", sorted(selected & names))
    return ent

def bundle(role, contents):
    info = plist(contents / "Info.plist")
    print(role, info.get("CFBundleShortVersionString"), info.get("CFBundleVersion"),
          sorted(k for k in info if k.endswith("UsageDescription")
                 or k in {"CMIOExtension", "SMPrivilegedExecutables", "XPCService"}))
    return inspect(role, contents / "MacOS" / info["CFBundleExecutable"])

bundle("Host", root)
for service in sorted((root / "XPCServices").glob("*.xpc")):
    bundle(service.stem, service / "Contents")
bundle("Setup", setup)
bundle("Login item", root / "Library/LoginItems/OpalLauncher.app/Contents")
ext, = (setup / "Library/SystemExtensions").glob("*.systemextension")
ent = bundle("Bundled extension", ext / "Contents")
copies = list((lib / "SystemExtensions").glob("*/" + ext.name))
print("Matching system bundles visible", len(copies))
for copy in copies:
    bundle("System copy", copy / "Contents")

shim, = plist(root / "Info.plist")["SMPrivilegedExecutables"]
inspect("Bundled shim", root / "Library/LaunchServices" / shim)
inspect("Installed shim", lib / "PrivilegedHelperTools" / shim)
job = plist(lib / "LaunchDaemons" / (shim + ".plist"))
lookup = ent.split("mach-lookup.global-name")[-1]
print("Shim matches", job["Label"] == shim, shim in job["MachServices"],
      shim in re.findall(r"\[String\] (.*)", lookup) and "mach-lookup.global-name" in ent)
bundle("DAL", dal)
assistants = plist(dal / "Info.plist")["CMIOHardwareAssistantServiceNames"]
for folder in ("LaunchAgents", "LaunchDaemons"):
    for path in sorted((lib / folder).glob("*opal*.plist")):
        data = plist(path)
        target = data.get("Program") or data["ProgramArguments"][0]
        print(folder, "shim", data["Label"] == shim, "DAL", data["Label"] in assistants,
              "matching event", "com.apple.iokit.matching" in data.get("LaunchEvents", {}),
              "target visible", Path(target).is_file())
for folder in ("Audio/Plug-Ins/HAL", "Extensions"):
    names = [item.name.lower() for item in (lib / folder).iterdir()]
    print(folder, "name matches", sum("opal" in n or "composer" in n for n in names))
PY
```

The launch job counts apply only to the named system folders and filename filter. Inspect matching filenames and target basenames privately to distinguish the older shim, updater and uninstaller. Check the host's Frameworks directory for Sparkle's updater, installer and downloader and for Sentry. Resource bundle names are packaging clues only. No inspection of resource contents or proprietary implementation is required.
