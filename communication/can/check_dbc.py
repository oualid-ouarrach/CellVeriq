"""Compare the checked-in DBC with frames emitted by the compiled C codec."""

from argparse import ArgumentParser
from math import isclose
from pathlib import Path
from subprocess import check_output

import cantools


FAULT_NAMES = (
    "CellUV", "CellOV", "DischargeOC", "ChargeOC",
    "Overtemperature", "Invalid", "Plausibility", "Stuck",
)


def check(condition, diagnostic):
    if not condition:
        raise AssertionError(diagnostic)


def fault_signals():
    return {
        f"{prefix}{name}": int(name == enabled)
        for prefix, enabled in (("Active", "CellUV"), ("Pending", "Overtemperature"))
        for name in FAULT_NAMES
    }


def expected_messages():
    return {
        0x320: ("CellVoltages", 8, {
            "Cell1Voltage": 2.750, "Cell2Voltage": 3.840,
            "Cell3Voltage": 3.890, "Cell4Voltage": 3.930,
        }),
        0x321: ("PackMeasurements", 8, {
            "PackVoltage": 14.410, "PackCurrent": -2.50, "PackTemperature": 55.4,
            "MeasurementsValid": 1, "SampleCounter": 42,
        }),
        0x322: ("SocState", 4, {
            "Soc": 53.21, "OperatingState": 2, "ChargeAllowed": 0, "DischargeAllowed": 0,
        }),
        0x323: ("FaultStatus", 2, fault_signals()),
    }


def check_fault_bits(message):
    for byte, prefix in enumerate(("Active", "Pending")):
        for bit, name in enumerate(FAULT_NAMES):
            payload = bytearray(2)
            payload[byte] = 1 << bit
            decoded = message.decode(payload, decode_choices=False)
            enabled = {signal for signal, value in decoded.items() if value}
            check(enabled == {f"{prefix}{name}"}, f"Wrong DBC mapping for {prefix}{name}")


def check_wire_limits(database):
    # Golden raw values are shared with the C unit tests by contract.
    cases = (
        (0x320, "0000FFFF3412500F", {
            "Cell1Voltage": 0, "Cell2Voltage": 65.535,
            "Cell3Voltage": 4.660, "Cell4Voltage": 3.920,
        }),
        (0x321, "0000008000800000", {
            "PackVoltage": 0, "PackCurrent": -327.68, "PackTemperature": -3276.8,
            "MeasurementsValid": 0, "SampleCounter": 0,
        }),
        (0x321, "FFFFFF7FFF7F01FF", {
            "PackVoltage": 65.535, "PackCurrent": 327.67, "PackTemperature": 3276.7,
            "MeasurementsValid": 1, "SampleCounter": 255,
        }),
        (0x322, "00000001", {
            "Soc": 0, "OperatingState": 0, "ChargeAllowed": 1, "DischargeAllowed": 0,
        }),
        (0x322, "C9140102", {
            "Soc": 53.21, "OperatingState": 1, "ChargeAllowed": 0, "DischargeAllowed": 1,
        }),
        (0x322, "10270200", {
            "Soc": 100, "OperatingState": 2, "ChargeAllowed": 0, "DischargeAllowed": 0,
        }),
    )
    for identifier, wire_hex, signals in cases:
        message = database.get_message_by_frame_id(identifier)
        check(message.encode(signals) == bytes.fromhex(wire_hex),
              f"Golden boundary payload differs for {message.name}: {wire_hex}")


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("demo", type=Path, help="Path to the built bms_can_demo executable")
    args = parser.parse_args()
    dbc_path = Path(__file__).with_name("CellVeriq.dbc")
    database = cantools.database.load_file(dbc_path, strict=True)
    lines = check_output([str(args.demo.resolve())], text=True).splitlines()
    frames = {}
    for line in lines:
        frame_id, payload = line.split("#")
        identifier = int(frame_id, 16)
        check(identifier not in frames, f"Duplicate C frame 0x{identifier:03X}")
        frames[identifier] = bytes.fromhex(payload)

    expected = expected_messages()
    check(frames.keys() == expected.keys(), "Unexpected C frame IDs")
    check({msg.frame_id for msg in database.messages} == expected.keys(), "Unexpected DBC IDs")

    for identifier, (name, length, expected_signals) in expected.items():
        message = database.get_message_by_frame_id(identifier)
        check(message.name == name and message.length == length, f"Wrong frame format for {name}")
        check(not message.is_extended_frame and not message.is_fd, f"{name} is not Classic CAN")
        check(message.cycle_time == 100, f"Wrong nominal period for {name}")
        check(len(frames[identifier]) == length, f"Wrong C payload length for {name}")
        decoded = message.decode(frames[identifier], decode_choices=False)
        check(decoded.keys() == expected_signals.keys(), f"Signal list differs for {name}")
        for signal, value in expected_signals.items():
            check(isclose(decoded[signal], value, abs_tol=1e-9), f"{name}.{signal} differs")
        check(message.encode(expected_signals) == frames[identifier], f"Payload differs for {name}")

    check_wire_limits(database)
    check_fault_bits(database.get_message_by_frame_id(0x323))
    print(f"DBC agrees with {len(frames)} C frames, six boundary vectors and all 16 fault bits")


if __name__ == "__main__":
    main()
