#!/usr/bin/env python3
import datetime
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile
from zoneinfo import ZoneInfo
from ipa_packaging import next_build_version, validate_unsigned_ipa, write_unsigned_ipa

root = Path(__file__).resolve().parents[1]
now = datetime.datetime.now(ZoneInfo("Europe/Paris"))
stamp = now.strftime("%Y-%m-%d-%H%M%S-%Z")
stem = "BitchPlay-iOS-" + stamp + "-unsigned"
output = root / "Builds"
output.mkdir(exist_ok=True)
ipa = output / (stem + ".ipa")
if ipa.exists():
    raise SystemExit("An artifact with this timestamp already exists.")
info_path = root / "BitchPlay/Info.plist"
info = plistlib.loads(info_path.read_bytes())
previous_versions = [info.get("CFBundleVersion")]
for record in output.glob("*.build.json"):
    previous_versions.append(json.loads(record.read_text()).get("build"))
version = next_build_version(now, previous_versions)
info["CFBundleVersion"] = version
info_path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_XML, sort_keys=False))

def sha(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()

def inputs():
    result = {}
    for base in [root / "BitchPlay", root / "AudioCore/BitchPlayAudioCore.xcframework",
                 root / "SabrBridge/BitchPlaySabr.xcframework"]:
        for path in sorted(base.rglob("*")):
            if path.is_file() and path.name != ".DS_Store":
                result[str(path.relative_to(root))] = sha(path)
    for name in ["project.yml", "BitchPlay.xcodeproj/project.pbxproj"]:
        result[name] = sha(root / name)
    return result

before = inputs()
manifest = {"captured_at": now.isoformat(), "build_inputs_only": True, "files": before}
manifest_path = output / (stem + ".sources.json")
manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
with tempfile.TemporaryDirectory(prefix="bp-release-") as archive_directory:
    archive = Path(archive_directory) / "BitchPlay.xcarchive"
    log_path = output / (stem + ".archive.log")
    command = [
        "xcodebuild", "-project", "BitchPlay.xcodeproj", "-scheme", "BitchPlay",
        "-configuration", "Release", "-destination", "generic/platform=iOS",
        "-derivedDataPath", "/tmp/bitchplay-ios-release-current", "-archivePath", str(archive),
        "ARCHS=arm64", "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO", "archive",
    ]
    print(json.dumps({"stage": "archive", "build": version, "log": str(log_path)}), flush=True)
    with log_path.open("w") as log:
        subprocess.run(command, cwd=root, stdout=log, stderr=subprocess.STDOUT, check=True)
    after = inputs()
    if before != after:
        changed = sorted(key for key in before.keys() | after.keys() if before.get(key) != after.get(key))
        raise SystemExit("Build inputs changed during archive: " + ", ".join(changed))
    app = archive / "Products/Applications/BitchPlay.app"
    built_info = plistlib.loads((app / "Info.plist").read_bytes())
    assert built_info["CFBundleVersion"] == version
    assert built_info["CFBundleIdentifier"] == "com.music.bitchplay.ios"
    assert not (app / "_CodeSignature").exists()
    assert not (app / "embedded.mobileprovision").exists()
    binary = app / built_info["CFBundleExecutable"]
    architecture = subprocess.check_output(["lipo", "-archs", str(binary)], text=True).strip()
    assert architecture == "arm64", architecture
    temporary = output / (stem + ".ipa.partial")
    try:
        write_unsigned_ipa(app, temporary)
        package_validation = validate_unsigned_ipa(temporary)
        temporary.rename(ipa)
    finally:
        temporary.unlink(missing_ok=True)
    metadata = {
        "built_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "build": version, "configuration": "Release", "platform": "iphoneos",
        "architecture": architecture, "signed": False,
        "source_manifest_sha256": sha(manifest_path),
        "app_binary_sha256": sha(binary), "ipa_sha256": sha(ipa),
        "ipa_size_bytes": ipa.stat().st_size, "sources_unchanged_during_archive": True,
        "package_validation": package_validation,
    }
    (output / (stem + ".build.json")).write_text(json.dumps(metadata, indent=2) + "\n")
    (output / (stem + ".sha256")).write_text(metadata["ipa_sha256"] + "  " + ipa.name + "\n")
    print(json.dumps({"stage": "complete", "ipa": str(ipa), **metadata}, indent=2), flush=True)
