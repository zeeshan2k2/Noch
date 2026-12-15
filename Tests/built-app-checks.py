"""Check generated bundle metadata that source/project checks cannot establish."""
import plistlib
import re
import sys
from pathlib import Path

app = Path(sys.argv[1])
with (app / 'Contents/Info.plist').open('rb') as file:
    info = plistlib.load(file)
assert info['CFBundleIdentifier'] == 'com.Noch'
assert info.get('NSAudioCaptureUsageDescription', '').strip(), 'Built app must contain the native system-audio permission message'
with (app / 'Contents/PlugIns/NochWidget.appex/Contents/Info.plist').open('rb') as file:
    widget_info = plistlib.load(file)
group = info.get('NochAppGroupIdentifier', '')
assert re.fullmatch(r'[A-Z0-9]{10}\.com\.Noch\.shared', group), 'App Group must contain the expanded signing team'
assert widget_info.get('NochAppGroupIdentifier') == group, 'App and widget must resolve the same shared group'
assert widget_info['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.widgetkit-extension'
print('Built app checks passed: native audio permission message, expanded shared group and embedded native widget.')
