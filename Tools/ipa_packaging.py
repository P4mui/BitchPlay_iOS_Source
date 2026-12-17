import datetime
from pathlib import Path, PurePosixPath
import plistlib
import re
import stat
import zipfile

def compatible_build_version(value):
    if not isinstance(value, str) or not re.fullmatch(r"[1-9][0-9]{0,3}\.[0-9]{1,2}\.[0-9]{1,2}", value):
        return False
    return all(str(int(part)) == part for part in value.split("."))

def next_build_version(now: datetime.datetime, previous=()):
    candidate = (int(now.strftime("%m%d")), now.hour, now.minute)
    for value in previous:
        if compatible_build_version(value):
            prior = tuple(map(int, value.split(".")))
        elif isinstance(value, str) and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", value):
            major, minor, patch = map(int, value.split("."))
            prior = (major, minor + (patch > 99), 0 if patch > 99 else patch)
        else:
            continue
        if prior >= candidate:
            major, minor, patch = prior
            patch += 1
            if patch > 99:
                minor, patch = minor + 1, 0
            if minor > 99:
                major, minor = major + 1, 0
            candidate = (major, minor, patch)
    result = ".".join(map(str, candidate))
    if not compatible_build_version(result):
        raise ValueError("Build version exceeds the compatible numeric range: " + result)
    return result

def write_unsigned_ipa(app: Path, target: Path):
    prefix = Path("Payload") / app.name
    with zipfile.ZipFile(target, "w", compression=zipfile.ZIP_DEFLATED,
                         compresslevel=9, allowZip64=False) as bundle:
        for directory in [Path("Payload"), prefix]:
            entry = zipfile.ZipInfo(directory.as_posix() + "/")
            entry.create_system = 3
            entry.external_attr = ((stat.S_IFDIR | 0o755) << 16) | 0x10
            bundle.writestr(entry, b"")
        for path in sorted(app.rglob("*")):
            relative = (prefix / path.relative_to(app)).as_posix()
            if path.name == ".DS_Store" or path.name.startswith("._"):
                continue
            if path.is_symlink():
                raise ValueError("Unexpected symlink in iOS application: " + str(path))
            if path.is_dir():
                entry = zipfile.ZipInfo(relative + "/")
                entry.create_system = 3
                entry.external_attr = ((stat.S_IFDIR | 0o755) << 16) | 0x10
                bundle.writestr(entry, b"")
            elif path.is_file():
                bundle.write(path, relative)

def validate_unsigned_ipa(path: Path):
    with zipfile.ZipFile(path) as bundle:
        entries = bundle.infolist()
        names = [entry.filename for entry in entries]
        if len(names) != len(set(names)):
            raise ValueError("Duplicate ZIP entries")
        if bundle.testzip() is not None:
            raise ValueError("Invalid ZIP checksum")
        for entry in entries:
            name = PurePosixPath(entry.filename)
            if name.is_absolute() or ".." in name.parts or "\\" in entry.filename:
                raise ValueError("Unsafe ZIP path")
            if entry.flag_bits & 1 or entry.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
                raise ValueError("Unsupported ZIP format")
            if not entry.filename.startswith("Payload/"):
                raise ValueError("Unexpected top-level ZIP entry")
            if "_CodeSignature" in name.parts or name.name == "embedded.mobileprovision":
                raise ValueError("Expected an unsigned package")
        roots = [name for name in names if re.fullmatch(r"Payload/[^/]+\.app/", name)]
        if "Payload/" not in names or len(roots) != 1:
            raise ValueError("Explicit Payload and single application directory entries are required")
        root = roots[0]
        info = plistlib.loads(bundle.read(root + "Info.plist"))
        if not compatible_build_version(info.get("CFBundleVersion")):
            raise ValueError("Incompatible CFBundleVersion: " + str(info.get("CFBundleVersion")))
        if info.get("CFBundlePackageType") != "APPL":
            raise ValueError("Invalid application bundle type")
        if info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]:
            raise ValueError("Expected an iPhoneOS build")
        if not info.get("CFBundleIdentifier") or not info.get("MinimumOSVersion"):
            raise ValueError("Missing application identity or deployment target")
        executable = info.get("CFBundleExecutable", "")
        if not executable or "/" in executable:
            raise ValueError("Invalid executable name")
        binary = bundle.getinfo(root + executable)
        if not (binary.external_attr >> 16) & 0o111:
            raise ValueError("Application executable has no executable permission")
        if bundle.read(binary)[:4] != b"\xcf\xfa\xed\xfe":
            raise ValueError("Expected a 64-bit Mach-O executable")
        required_directories = {str(PurePosixPath(name).parent) + "/" for name in names if name != "Payload/"}
        if not required_directories.issubset(names):
            raise ValueError("Missing explicit parent directory entries")
        return {"bundle_id": info["CFBundleIdentifier"], "build": info["CFBundleVersion"],
                "entries": len(entries), "explicit_directories": True, "zip_crc_valid": True}
