"""Verify one C-encoded snapshot across a userspace virtual CAN bus or Linux vcan."""

from argparse import ArgumentParser
import json
from pathlib import Path
from subprocess import CalledProcessError, check_output

import can


def require_vcan(interface):
    result = check_output(["ip", "-details", "-json", "link", "show", "dev", interface],
                          text=True)
    devices = json.loads(result)
    if len(devices) != 1 or devices[0].get("linkinfo", {}).get("info_kind") != "vcan":
        raise ValueError(f"{interface} must be a Linux vcan interface")
    if "UP" not in devices[0].get("flags", []):
        raise ValueError(f"{interface} must be up")


def read_demo(executable):
    output = check_output([str(executable.resolve())], text=True)
    frames = []
    for line in output.splitlines():
        identifier, data = line.split("#")
        frames.append(can.Message(arbitration_id=int(identifier, 16), data=bytes.fromhex(data),
                                  is_extended_id=False, check=True))
    if len(frames) != 4:
        raise ValueError("Expected one four-frame snapshot from the C demo")
    return frames


def loopback(backend, channel, frames):
    with (can.Bus(interface=backend, channel=channel, ignore_config=True) as receiver,
          can.Bus(interface=backend, channel=channel, ignore_config=True) as sender):
        for expected in frames:
            sender.send(expected, timeout=2)
            received = receiver.recv(timeout=2)
            if received is None or not expected.equals(received, timestamp_delta=None,
                                                       check_channel=False, check_direction=False):
                raise ValueError(f"Loopback mismatch for 0x{expected.arbitration_id:03X}")
            data = bytes(received.data).hex(" ").upper()
            print(f"{channel}  {received.arbitration_id:03X}  [{received.dlc}]  {data}")


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("demo", type=Path, help="Path to the built bms_can_demo executable")
    parser.add_argument("--interface", help="Dedicated Linux vcan interface (optional)")
    args = parser.parse_args()
    try:
        if args.interface is None:
            loopback("virtual", "CellVeriq", read_demo(args.demo))
        else:
            require_vcan(args.interface)
            loopback("socketcan", args.interface, read_demo(args.demo))
    except (OSError, CalledProcessError, ValueError, can.CanError) as error:
        parser.exit(1, f"Virtual CAN demonstration failed: {error}\n")


if __name__ == "__main__":
    main()
