"""The machine's readings as one JSON line every 1.5 s, for the bar's control panel.

It runs only while the panel is open and ends when the bar that started it
is gone. `cpu` is per cent, `cores` are each thread's share, sizes (memory, root disk) are bytes,
`temp` is °C, `fan` rpm, `watts` the battery's draw and `brightness` the
backlight's share; -1 stands for what the machine does not report.
"""

import glob
import json
import os
import time


def read(path):
    try:
        with open(path) as file:
            return file.read().strip()
    except (OSError, TypeError):
        return None


def number(path, scale=1.0):
    value = read(path)
    return float(value) / scale if value and value.lstrip("-").isdigit() else -1


def first(pattern):
    found = sorted(glob.glob(pattern))
    return found[0] if found else None


def cpu():
    """Total and busy ticks of the whole CPU ("cpu") and of each thread."""
    rows = {}
    with open("/proc/stat") as file:
        for line in file:
            if not line.startswith("cpu"):
                break
            name, *ticks = line.split()
            ticks = [int(tick) for tick in ticks[:8]]
            rows[name] = (sum(ticks), sum(ticks) - ticks[3] - ticks[4])
    return rows


def memory():
    fields = {}
    with open("/proc/meminfo") as file:
        for line in file:
            name, value = line.split(":")
            fields[name] = int(value.split()[0]) * 1024
    return fields["MemTotal"], fields["MemTotal"] - fields["MemAvailable"]


def main():
    sensor = next((hwmon + "/temp1_input" for hwmon in sorted(glob.glob("/sys/class/hwmon/hwmon*"))
                   if read(hwmon + "/name") in ("k10temp", "coretemp", "zenpower")), None)
    fan = first("/sys/class/hwmon/hwmon*/fan1_input")
    battery = first("/sys/class/power_supply/BAT*/power_now")
    backlight = first("/sys/class/backlight/*")

    parent = os.getppid()
    last = cpu()
    time.sleep(0.4)
    while os.getppid() == parent:
        now = cpu()

        def share(name):
            total = now[name][0] - last[name][0]
            return (now[name][1] - last[name][1]) / total if total > 0 else 0

        threads = sorted((name for name in now if name != "cpu"), key=lambda name: int(name[3:]))
        total, used = memory()
        level, most = number(backlight and backlight + "/brightness"), number(backlight and backlight + "/max_brightness")
        disk = os.statvfs("/")
        print(json.dumps({
            "cpu": round(100 * share("cpu")),
            "cores": [round(share(name), 3) for name in threads],
            "load": float(read("/proc/loadavg").split()[0]),
            "memTotal": total,
            "memUsed": used,
            "diskTotal": disk.f_blocks * disk.f_frsize,
            "diskUsed": (disk.f_blocks - disk.f_bfree) * disk.f_frsize,
            "diskFree": disk.f_bavail * disk.f_frsize,
            "temp": round(number(sensor, 1000)),
            "fan": round(number(fan)),
            "watts": round(number(battery, 1e6), 1),
            "brightness": round(level / most, 3) if most > 0 else -1,
        }), flush=True)
        last = now
        time.sleep(1.5)


if __name__ == "__main__":
    main()
