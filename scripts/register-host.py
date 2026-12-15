#!/usr/bin/env python3
"""Explicit development setup. Does nothing unless invoked by the owner."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

parser = argparse.ArgumentParser(description="Compile/register the development Chrome native host, or remove it.")
parser.add_argument('--extension-id')
parser.add_argument('--socket', help='Exact socket path shown in Noch Settings')
parser.add_argument('--uninstall', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
host_dir = Path.home() / 'Library/Application Support/Nochy/NativeHost'
manifest = Path.home() / 'Library/Application Support/Google/Chrome/NativeMessagingHosts/com.nochy.bridge.json'
if args.uninstall:
    manifest.unlink(missing_ok=True)
    for name in ('nochy-host', 'config.json'):
        (host_dir / name).unlink(missing_ok=True)
    if host_dir.exists():
        host_dir.rmdir()
    print('Removed Noch development host. Remove the extension separately in chrome://extensions.')
else:
    if not args.extension_id or not re.fullmatch('[a-p]{32}', args.extension_id):
        parser.error('--extension-id must be the 32-character ID from chrome://extensions')
    if not args.socket or not os.path.isabs(args.socket) or len(os.fsencode(args.socket)) >= 104:
        parser.error('--socket must be the absolute socket path from Noch Settings, under 104 bytes')
    host_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    executable = host_dir / 'nochy-host'
    subprocess.run(['xcrun', 'swiftc', '-O', str(root / 'NativeHost/main.swift'), '-o', str(executable)], check=True)
    os.chmod(executable, 0o700)
    config = host_dir / 'config.json'
    config.write_text(json.dumps({'socketPath': args.socket, 'extensionID': args.extension_id}, indent=2))
    os.chmod(config, 0o600)
    manifest.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_text(json.dumps({'name': 'com.nochy.bridge', 'description': 'Noch development bridge',
                                    'path': str(executable), 'type': 'stdio',
                                    'allowed_origins': [f'chrome-extension://{args.extension_id}/']}, indent=2))
    os.chmod(manifest, 0o600)
    print('Development host registered. Reload the extension and YouTube Music. This helper is not distribution-signed.')
