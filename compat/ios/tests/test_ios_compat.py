import importlib.util
import plistlib
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("ios_compat", HERE.parent / "ios_compat.py")
ios_compat = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(ios_compat)


def test_analyze_fake_ipa(tmp_path):
    info = {"CFBundleIdentifier": "com.example.demo", "CFBundleName": "Demo",
            "CFBundleExecutable": "Demo", "MinimumOSVersion": "15.0",
            "CFBundleSupportedPlatforms": ["iPhoneOS"]}
    ipa = tmp_path / "Demo.ipa"
    with zipfile.ZipFile(ipa, "w") as z:
        z.writestr("Payload/Demo.app/Info.plist", plistlib.dumps(info))
        z.writestr("Payload/Demo.app/Demo", b"\xcf\xfa\xed\xfe" + b"\x00" * 64)
        z.writestr("Payload/Demo.app/Frameworks/ExampleKit.framework/Info.plist",
                   plistlib.dumps({"CFBundleName": "ExampleKit"}))
    report = ios_compat.analyze(ipa)
    assert report["bundle_id"] == "com.example.demo"
    assert report["binary_format"].startswith("Mach-O")
    assert report["ejecutable_en_genesis"] is False
    assert "ExampleKit.framework" in report["embedded_frameworks"]
    assert report["app_name"] == "Demo"
    assert report["minimum_os_version"] == "15.0"
    assert report["supported_platforms"] == ["iPhoneOS"]


def test_analyze_malformed_field_types(tmp_path):
    info = {"CFBundleIdentifier": 123, "CFBundleName": "Demo",
            "CFBundleExecutable": ["x"], "MinimumOSVersion": {"nested": True},
            "CFBundleSupportedPlatforms": "iPhoneOS"}
    ipa = tmp_path / "Demo.ipa"
    with zipfile.ZipFile(ipa, "w") as z:
        z.writestr("Payload/Demo.app/Info.plist", plistlib.dumps(info))
        z.writestr("Payload/Demo.app/Demo", b"\xcf\xfa\xed\xfe" + b"\x00" * 64)
    report = ios_compat.analyze(ipa)
    assert report["ejecutable_en_genesis"] is False
    assert report["executable"] == "Demo"
    assert report["bundle_id"] is None
    assert report["minimum_os_version"] is None
    assert report["supported_platforms"] is None
