"""Validate app/helper wiring without building or installing either executable."""
import base64
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess

project = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', 'Noch.xcodeproj/project.pbxproj']))
objects = project['objects']
app = next(value for value in objects.values() if value.get('isa') == 'PBXNativeTarget' and value.get('name') == 'Noch')
helper_id, helper = next((key, value) for key, value in objects.items() if value.get('isa') == 'PBXNativeTarget' and value.get('name') == 'nochy-host')
assert any(objects[key]['target'] == helper_id for key in app['dependencies']), 'App must build helper dependency'
phases = [objects[key] for key in app['buildPhases']]
embed = next(value for value in phases if value['isa'] == 'PBXCopyFilesBuildPhase' and value.get('dstPath') == 'Contents/Helpers')
assert embed['dstPath'] == 'Contents/Helpers' and (str(embed.get('dstSubfolderSpec')) == '1' or embed.get('dstSubfolder') == 'Wrapper')
assert 'CodeSignOnCopy' in objects[embed['files'][0]]['settings']['ATTRIBUTES']
resources = next(value for value in phases if value['isa'] == 'PBXResourcesBuildPhase')
assert any(objects[objects[key]['fileRef']]['path'] == 'BrowserExtension/NochBrowserExtension' for key in resources['files'])
for config in objects[app['buildConfigurationList']]['buildConfigurations']:
    settings = objects[config]['buildSettings']
    assert settings['INFOPLIST_KEY_CFBundleDisplayName'] == 'Noch', 'Renamed app display identity'
    assert settings['INFOPLIST_KEY_LSUIElement'] == 'NO', 'Normal Dock/reopen interface'
    assert settings['ENABLE_APP_SANDBOX'] == 'YES'
    assert settings['CODE_SIGN_ENTITLEMENTS'] == 'Noch/Noch.entitlements'
    assert settings.get('INFOPLIST_KEY_NSAppleEventsUsageDescription')
manifest = json.loads(Path('BrowserExtension/NochBrowserExtension/manifest.json').read_text())
expected_id = ''.join(chr(ord('a') + int(c, 16)) for c in hashlib.sha256(base64.b64decode(manifest['key'])).hexdigest()[:32])
assert expected_id in Path('Noch/Bridge/BrowserConnectionSetup.swift').read_text(), 'Host origin must match fixed extension key'
assert '<all_urls>' not in manifest['host_permissions'], 'Generic site access uses explicit activeTab'
assert {'activeTab', 'scripting', 'nativeMessaging'} <= set(manifest['permissions'])
for script in manifest['content_scripts']:
    for file in script['js']:
        assert Path('BrowserExtension/NochBrowserExtension', file).is_file()
with Path('Noch/Noch.entitlements').open('rb') as file:
    entitlements = plistlib.load(file)
assert entitlements['com.apple.security.app-sandbox']
assert entitlements['com.apple.security.device.audio-input'], 'Core Audio tap input requires sandbox audio input access'
assert set(entitlements['com.apple.security.scripting-targets']['com.apple.Music']) == {'com.apple.Music.playback', 'com.apple.Music.library.read'}
assert entitlements['com.apple.security.temporary-exception.apple-events'] == ['com.spotify.client']
print('Project checks passed: bundled/signed helper, extension resources, normal app lifecycle, fixed extension identity and scoped permissions.')

system_target_id, system_target = next((key, value) for key, value in objects.items() if value.get('isa') == 'PBXNativeTarget' and value.get('name') == 'MediaRemoteAdapter')
assert any(objects[key]['target'] == system_target_id for key in app['dependencies'])
framework_embed = next(value for value in phases if value['isa'] == 'PBXCopyFilesBuildPhase' and (str(value.get('dstSubfolderSpec')) == '10' or value.get('dstSubfolder') == 'Frameworks'))
assert 'CodeSignOnCopy' in objects[framework_embed['files'][0]]['settings']['ATTRIBUTES']
app_frameworks = next(value for value in phases if value['isa'] == 'PBXFrameworksBuildPhase')
assert not any(objects[objects[key]['fileRef']].get('path') == 'MediaRemoteAdapter.framework' for key in app_frameworks['files']), 'System adapter must be embedded, not linked into the GUI'
resource_paths = {objects[objects[key]['fileRef']]['path'] for key in resources['files']}
assert 'Vendor/MediaRemoteAdapter/bin/mediaremote-adapter.pl' in resource_paths
assert 'Vendor/MediaRemoteAdapter/LICENSE' in resource_paths
framework_sources = next(objects[key] for key in system_target['buildPhases'] if objects[key]['isa'] == 'PBXSourcesBuildPhase')
for key in framework_sources['files']:
    source = objects[objects[key]['fileRef']]['path']
    assert Path(source).is_file()
    assert '/src/test/' not in source, 'Do not bundle/run the synthetic playback test app'
print('System adapter checks passed: embedded framework, source dependency, script/license resources and Noch display name.')

widget_id, widget = next((key, value) for key, value in objects.items() if value.get('isa') == 'PBXNativeTarget' and value.get('name') == 'NochWidget')
assert any(objects[key]['target'] == widget_id for key in app['dependencies'])
widget_embed = next(value for value in phases if value['isa'] == 'PBXCopyFilesBuildPhase' and (str(value.get('dstSubfolderSpec')) == '13' or value.get('dstSubfolder') == 'PlugIns'))
assert any(objects[objects[key]['fileRef']].get('path') == 'NochWidget.appex' for key in widget_embed['files'])
with Path('WidgetSupport/Widget.entitlements').open('rb') as file:
    widget_entitlements = plistlib.load(file)
assert widget_entitlements['com.apple.security.app-sandbox']
assert widget_entitlements['com.apple.security.application-groups'] == entitlements['com.apple.security.application-groups'] == ['$(DEVELOPMENT_TEAM).com.Noch.shared']
with Path('WidgetSupport/Info.plist').open('rb') as file:
    widget_info = plistlib.load(file)
    assert widget_info['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.widgetkit-extension'
    assert widget_info['NochAppGroupIdentifier'] == '$(DEVELOPMENT_TEAM).com.Noch.shared'
for target in (app, widget):
    source_phase = next(objects[key] for key in target['buildPhases'] if objects[key]['isa'] == 'PBXSourcesBuildPhase')
    assert any(objects[objects[key]['fileRef']].get('path') == 'Shared/NativeMusicWidget.swift' for key in source_phase['files'])
for config in objects[app['buildConfigurationList']]['buildConfigurations']:
    settings = objects[config]['buildSettings']
    assert settings['INFOPLIST_FILE'] == 'AppSupport/Info.plist'
print('Native widget checks passed: embedded extension, shared intent source, matching App Groups, and audio usage description.')

with Path("AppSupport/Info.plist").open("rb") as file:
    app_info = plistlib.load(file)
    assert app_info["NochAppGroupIdentifier"] == widget_info["NochAppGroupIdentifier"]
    assert app_info["NSAudioCaptureUsageDescription"].strip()
