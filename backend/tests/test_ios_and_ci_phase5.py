"""Faz 5: iOS platform yapılandırması, izinler, App Store ikon uyumluluğu
ve Codemagic CI/CD doğrulama testleri."""

from __future__ import annotations

from pathlib import Path
import struct

REPO_ROOT = Path(__file__).resolve().parents[2]
IOS_ROOT = REPO_ROOT / "mobile" / "ios"


def test_ios_info_plist_and_entitlements_meet_app_store_requirements() -> None:
    info_plist = (IOS_ROOT / "Runner" / "Info.plist").read_text(encoding="utf-8")
    assert "<string>FoodLens</string>" in info_plist
    assert "NSCameraUsageDescription" in info_plist
    assert "NSPhotoLibraryUsageDescription" in info_plist
    assert "ITSAppUsesNonExemptEncryption" in info_plist
    # Apple ATS kuralı: üretimde HTTP istisnası açılmamalı
    assert "NSAllowsArbitraryLoads" not in info_plist

    entitlements = (IOS_ROOT / "Runner" / "Runner.entitlements").read_text(
        encoding="utf-8"
    )
    assert "com.apple.developer.applesignin" in entitlements

    pbxproj = (
        IOS_ROOT / "Runner.xcodeproj" / "project.pbxproj"
    ).read_text(encoding="utf-8")
    assert "IPHONEOS_DEPLOYMENT_TARGET = 15.0;" in pbxproj
    assert pbxproj.count("CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;") == 3

    podfile = (IOS_ROOT / "Podfile").read_text(encoding="utf-8")
    assert "platform :ios, '15.0'" in podfile


def test_ios_app_delegate_registers_apple_auth_and_storekit2_channels() -> None:
    swift_src = (IOS_ROOT / "Runner" / "AppDelegate.swift").read_text(encoding="utf-8")
    assert "import AuthenticationServices" in swift_src
    assert "import StoreKit" in swift_src
    assert 'name: "com.foodwise/apple_auth"' in swift_src
    assert 'name: "com.foodwise/revenuecat"' in swift_src
    assert "engineBridge.applicationRegistrar.messenger()" in swift_src


def test_ios_marketing_icon_is_1024x1024_opaque_rgb_png() -> None:
    """App Store Connect 1024x1024 ikonunda şeffaflık (alpha) kanalını reddeder."""
    icon_path = (
        IOS_ROOT
        / "Runner"
        / "Assets.xcassets"
        / "AppIcon.appiconset"
        / "Icon-App-1024x1024@1x.png"
    )
    data = icon_path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    width, height, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
    assert width == 1024
    assert height == 1024
    assert bit_depth == 8
    # PNG color_type == 2 => Truecolor RGB (alpha kanalı yok!)
    assert color_type == 2


def test_codemagic_yaml_defines_unsigned_check_and_testflight_workflows() -> None:
    cm = (REPO_ROOT / "codemagic.yaml").read_text(encoding="utf-8")
    assert "ios-unsigned-check:" in cm
    assert "ios-testflight-release:" in cm
    assert "com.foodwise.foodwise" in cm
    assert "flutter build ipa --release" in cm
    assert "submit_to_testflight: true" in cm
    assert "API_BASE_URL" in cm
