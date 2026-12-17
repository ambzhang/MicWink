"""Read a short built-in sample through a dedicated virtual device; does not change macOS input."""
import selectors
import subprocess
import sys
from pathlib import Path
runner, receiver, wav = map(Path, sys.argv[1:])
def line(process, seconds):
    with selectors.DefaultSelector() as s:
        s.register(process.stdout, selectors.EVENT_READ)
        if not s.select(seconds):
            raise RuntimeError("Timed out waiting for the dedicated virtual audio device.")
    return process.stdout.readline().decode().strip()
with subprocess.Popen([runner, "--inspect", wav], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0) as sender:
    try:
        ready = line(sender, 20)
        assert ready.startswith("READY local.micwink.community.mic.")
        with subprocess.Popen([receiver, ready.split()[1]], stdout=subprocess.PIPE, bufsize=0) as sink:
            try:
                assert line(sink, 25) == "LISTENING"
                sender.stdin.write(b"PLAY\n")
                assert line(sender, 15) == "PLAYING" and line(sender, 15) == "DONE"
                print(line(sink, 15))
                assert sink.wait(timeout=5) == 0
            finally:
                if sink.poll() is None:
                    sink.terminate()
    finally:
        sender.stdin.close()
