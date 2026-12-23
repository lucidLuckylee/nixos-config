"""Send a prompt to the Pi session that was last given one (see inbox.ts).

pi-send [--to PID] TEXT...   send the text
pi-send [--to PID] --voice   first call: record from the microphone; second call:
                             stop, transcribe with Parakeet ($PI_VOICE_MODEL)
                             and send the text (the bar's Pi menu has the button)
pi-send --dictate            record and print what was said so far, a line per
                             pass, and between them how loud it is, as a tab
                             and the RMS, 0..1; SIGINT ends it with the final line
                             (voice.ts)
pi-send --reload             have every Pi session reload its extensions
"""
import json
import os
import signal
import socket
import subprocess
import sys
import threading
import time
import wave
from array import array
from pathlib import Path

RUN = Path(os.environ["XDG_RUNTIME_DIR"])
INBOX = RUN / "pi-inbox"
RECORDING = RUN / "pi-voice.json"
WAV = RUN / "pi-voice.wav"


def alive(pid):
    return Path(f"/proc/{pid}").exists()


def target(pid=None):
    if pid:
        return INBOX / f"{pid}.sock"
    sockets = [s for s in INBOX.glob("*.sock") if alive(s.stem)] if INBOX.is_dir() else []
    if not sockets:
        sys.exit("pi-send: no Pi session is running")
    return max(sockets, key=lambda s: s.stat().st_mtime)


def send(sock, **message):
    with socket.socket(socket.AF_UNIX) as connection:
        connection.connect(str(sock))
        connection.sendall(json.dumps(message).encode() + b"\n")


def transcribe(wav, run=subprocess.run):
    heard = run(
        ["parakeet-cli", "-m", os.environ["PI_VOICE_MODEL"], "-f", str(wav), "-np", "-t", str(os.cpu_count() // 2 or 1)],
        capture_output=True, text=True, check=True,
    ).stdout
    return " ".join(heard.split())


RATE = 2 * 16000  # bytes a second: 16 kHz, 16 bit, mono


def pause(pcm):
    """Where the last pause in the speech is, as a byte offset, or 0."""
    frame = RATE // 20
    levels = [max(map(abs, array("h", pcm[i:i + frame]))) for i in range(0, len(pcm) - frame, frame)]
    quiet = sorted(levels)[len(levels) * 9 // 10] * 0.15
    run = 0
    for i in reversed(range(len(levels))):
        run = run + 1 if levels[i] < quiet else 0
        if run == 6:
            return (i + 3) * frame
    return 0


def dictate():
    """Transcribes while the recording runs: what is said is printed again and
    again, as far as it got. Speech before a pause is transcribed once and
    kept, so a pass, and the wait after the key is let go, stays short."""
    recorder = subprocess.Popen(
        ["pw-record", "--rate", "16000", "--channels", "1", "--format", "s16", "--raw", "-"], stdout=subprocess.PIPE
    )
    pcm = bytearray()
    released = False
    printing = threading.Lock()

    def say(line):
        with printing:
            print(line, flush=True)

    def read():
        for chunk in iter(lambda: recorder.stdout.read(3200), b""):
            pcm.extend(chunk)
            if not released:
                samples = array("h", chunk[:len(chunk) & ~1])
                # Without its mean: the microphone starts with a large offset that decays.
                mean = sum(samples) / (len(samples) or 1)
                say(f"\t{(sum((x - mean) ** 2 for x in samples) / (len(samples) or 1)) ** 0.5 / 32768:.4f}")

    reader = threading.Thread(target=read)
    reader.start()
    running = None  # the pass a release cuts short

    def release(*_):
        nonlocal released
        if not released:
            released = True
            recorder.terminate()
            if running:
                running.kill()

    def run(*args, **options):
        nonlocal running
        with subprocess.Popen(*args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as running:
            if released and not last:
                running.kill()
            out, err = running.communicate()
        if running.returncode:
            raise subprocess.CalledProcessError(running.returncode, args[0], out, err)
        return subprocess.CompletedProcess(args[0], 0, out, err)

    def cancel(*_):
        release()
        sys.exit(1)

    signal.signal(signal.SIGINT, release)
    signal.signal(signal.SIGTERM, cancel)
    wav = RUN / f"pi-dictate-{os.getpid()}.wav"
    kept, start, shown = "", 0, ""  # what was said in pcm[:start]
    try:
        while True:
            last = released
            if last:
                reader.join()
            end = len(pcm) - len(pcm) % 2
            keep = last
            if not last and end - start > 8 * RATE:
                cut = pause(pcm[start:end])
                if cut > 2 * RATE:
                    end, keep = start + cut, True
            if end - start < RATE // 2:
                if last:
                    break
                time.sleep(0.1)
                continue
            with wave.open(str(wav), "wb") as out:
                out.setnchannels(1)
                out.setsampwidth(2)
                out.setframerate(16000)
                out.writeframes(pcm[start:end])
            try:
                text = f"{kept} {transcribe(wav, run)}".strip()
            except subprocess.CalledProcessError as error:
                if released and not last:
                    continue
                sys.exit(f"pi-send: {error.stderr.strip().splitlines()[-1]}")
            if keep:
                kept, start = text, end
            if text != shown:
                say(text)
                shown = text
            if last:
                break
    finally:
        recorder.terminate()
        wav.unlink(missing_ok=True)


def voice(pid):
    if not RECORDING.exists():
        sock = target(pid)
        recorder = subprocess.Popen(
            ["pw-record", "--rate", "16000", "--channels", "1", str(WAV)], start_new_session=True
        )
        RECORDING.write_text(json.dumps({"pid": recorder.pid, "sock": str(sock)}))
        send(sock, status="● listening, press the key again to send")
        return

    recording = json.loads(RECORDING.read_text())
    RECORDING.unlink()
    sock = Path(recording["sock"])
    if alive(recording["pid"]):
        os.kill(recording["pid"], signal.SIGINT)
        while alive(recording["pid"]):
            time.sleep(0.05)
    try:
        send(sock, status="transcribing…")
        text = transcribe(WAV)
        if text:
            send(sock, text=text)
    finally:
        send(sock, status="")
        WAV.unlink(missing_ok=True)


if __name__ == "__main__":
    args = sys.argv[1:]
    pid = args[1] if args[:1] == ["--to"] and len(args) > 1 else None
    if pid:
        args = args[2:]
    if args == ["--dictate"]:
        dictate()
    elif args == ["--reload"]:
        for sock in INBOX.glob("*.sock"):
            # A session that just went away is not worth failing a rebuild.
            try:
                send(sock, reload=True)
            except OSError:
                pass
    elif args == ["--voice"]:
        voice(pid)
    elif args:
        send(target(pid), text=" ".join(args))
    else:
        sys.exit(__doc__)
