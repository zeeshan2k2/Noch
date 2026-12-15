"""Exercise the actual native relay with local protocol fixtures; no browser/app is launched."""
import json
import os
from pathlib import Path
import select
import shutil
import socket
import struct
import subprocess
import sys
import tempfile

binary = Path(sys.argv[1])
origin = 'chrome-extension://' + 'a' * 32 + '/'
def frame(value):
    body = json.dumps(value).encode()
    return struct.pack('<I', len(body)) + body

def exact(stream, count):
    result = b''
    while len(result) < count:
        ready, _, _ = select.select([stream], [], [], 4)
        assert ready, 'Relay response timed out'
        part = os.read(stream.fileno(), count - len(result))
        assert part, 'Unexpected relay EOF'
        result += part
    return result

with tempfile.TemporaryDirectory(prefix='nochy-relay-', dir='/tmp') as temporary:
    directory = Path(temporary)
    executable = directory / 'host'
    shutil.copy2(binary, executable)
    path = str(directory / 'bridge.sock')
    (directory / 'config.json').write_text(json.dumps({'socketPath': path, 'extensionID': 'a' * 32}))
    rejected = subprocess.run([str(executable), 'chrome-extension://' + 'b' * 32 + '/'], capture_output=True, timeout=4)
    assert rejected.returncode != 0 and rejected.stdout == b'', 'Reject untrusted extension origin without stdout diagnostics'
    with socket.socket(socket.AF_UNIX) as server:
        server.bind(path)
        server.listen(1)
        server.settimeout(4)
        process = subprocess.Popen([str(executable), origin], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            peer, _ = server.accept()
            with peer:
                peer.settimeout(4)
                snapshot = frame({'version': 1, 'type': 'snapshot', 'snapshot': {'sessionID': 'fixture'}})
                # Exercise fragmented framing in both directions.
                process.stdin.write(snapshot[:2]); process.stdin.flush()
                process.stdin.write(snapshot[2:]); process.stdin.flush()
                received = b''
                while len(received) < len(snapshot): received += peer.recv(4096)
                assert received == snapshot, 'Browser-to-app bytes preserved'
                command = frame({'version': 1, 'type': 'command', 'command': 'pause'})
                peer.sendall(command[:3]); peer.sendall(command[3:])
                assert exact(process.stdout, len(command)) == command, 'App-to-browser bytes preserved'
                process.stdin.write(struct.pack('<I', 65537)); process.stdin.flush()
                process.wait(timeout=4)
                assert process.returncode != 0, 'Oversized input must fail closed'
                assert process.stdout.read() == b'', 'No unframed diagnostic output'
        finally:
            if process.poll() is None: process.kill()
            process.communicate(timeout=4)
print('Native relay checks passed: origin, same-user connection, bidirectional fragmented frames, oversize rejection, clean stdout.')
