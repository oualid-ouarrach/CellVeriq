# Classic CAN application protocol

The BMS publishes four standard 11-bit Classic CAN data frames at a nominal
100 ms period. A publication uses one measurement and diagnostic snapshot
and sends frames in ascending identifier order. The sender owns the schedule,
sample counter and transport. All four frames are telemetry.

| Identifier | Decimal DBC ID | Message | DLC | Payload |
| --- | ---: | --- | ---: | --- |
| `0x320` | 800 | `CellVoltages` | 8 | Cell voltages 1–4 at bytes 0–1, 2–3, 4–5 and 6–7 |
| `0x321` | 801 | `PackMeasurements` | 8 | Pack voltage at bytes 0–1, current at 2–3, temperature at 4–5, validity in byte 6 bit 0 and sample counter in byte 7 |
| `0x322` | 802 | `SocState` | 4 | SOC at bytes 0–1, operating state in byte 2, charge and discharge permission in byte 3 bits 0 and 1 |
| `0x323` | 803 | `FaultStatus` | 2 | Active fault mask in byte 0, pending fault mask in byte 1 |

Byte and bit indices are zero-based. All multibyte fields use little-endian
(Intel) order. Signed fields use two's-complement encoding. All offsets are
zero. Encoders set reserved bits to zero and decoders reject nonzero reserved
bits in the validity and permission bytes.

| Signal | Wire type | Resolution | Representable range |
| --- | --- | --- | --- |
| Cell and pack voltages | Unsigned 16-bit | 0.001 V | 0–65.535 V |
| Pack current | Signed 16-bit | 0.01 A | −327.68 to +327.67 A |
| Pack temperature | Signed 16-bit | 0.1 °C | −3276.8 to +3276.7 °C |
| SOC | Unsigned 16-bit | 0.01 percentage point | 0–100% |
| Operating state | Unsigned 8-bit | 1 | 0 NORMAL, 1 WARNING, 2 FAULT |
| Measurement validity and permissions | Unsigned 1-bit | 1 | 0 false, 1 true |
| Sample counter | Unsigned 8-bit | 1 | 0–255, wraps on the next snapshot |

Positive current discharges the pack. The wire ranges describe encoding
capacity. Firmware defines the sensor plausibility and protection thresholds.
A publication adapter converts finite values to the nearest declared wire
unit and checks bounds before narrowing. For example, `14.410 V` becomes
`14410` and a fractional SOC of `0.5321` becomes `5321`. When the
producer supplies an invalid sample, `MeasurementsValid` is zero and
consumers discard the measurement values in both measurement frames. Any
unrepresentable field can use zero as its placeholder in that snapshot. The
diagnostic frames retain their meaning.

The counter advances once per publication, including publications with
invalid measurements. It can identify gaps in the pack measurement stream.
The other frames carry no shared transaction identifier or timestamp. A
receiver requiring a coherent snapshot must handle missing or out-of-order
frames with an application-level freshness policy.

## Fault bits

Each bit has the same meaning in both mask bytes. Active faults have passed
the firmware's assertion logic. Pending faults describe current detections
that have yet to become active.

| Bit | Meaning |
| ---: | --- |
| 0 | Cell undervoltage |
| 1 | Cell overvoltage |
| 2 | Discharge overcurrent |
| 3 | Charge overcurrent |
| 4 | Overtemperature |
| 5 | Invalid acquisition or timing |
| 6 | Measurement plausibility failure |
| 7 | Stuck sensor detection |

The DBC exposes each bit as an individual Boolean signal. The portable API in
[`bms_can.h`](../firmware/include/bms_can.h) takes already-quantized fields and
checks message identifier, DLC, reserved bits, SOC range and state code.
The adapter screens extended, remote, error and CAN FD frames before calling
the decoder. The portable interface has no bus driver or memory allocation
and leaves output arguments intact when a codec rejects an input.

## Verification on virtual CAN

From the repository root, point the commands below to the compiled
`bms_can_demo` executable. Linux single-configuration CMake paths are shown.
Windows multi-configuration builds typically place the executable at
`build/Release/bms_can_demo.exe`.

```sh
python -m pip install -r requirements-dev.txt
python communication/can/check_dbc.py build/bms_can_demo
python communication/can/demo_vcan.py build/bms_can_demo
```

The executable emits one example snapshot encoded with the production C
codec. The DBC checker compares the C payloads to independent cantools
encoding and decoding and walks all fault signal bits. The virtual
demonstration sends those same C payloads between two in-process virtual CAN
endpoints and verifies the received frames.

For a Linux kernel SocketCAN demonstration, create a dedicated virtual
interface and supply it to the same script.

```sh
sudo modprobe vcan
sudo ip link add dev vcan0 type vcan
sudo ip link set dev vcan0 up
python communication/can/demo_vcan.py build/bms_can_demo --interface vcan0
```

In MATLAB R2024b with Vehicle Network Toolbox, run from the repository root.

```matlab
addpath(fullfile(pwd, 'communication', 'can'));
rx = demo_can_matlab();
```

The demo opens MathWorks Virtual CAN channels 1 and 2 within the same MATLAB
session, sends five snapshots at the nominal period, checks received IDs and
payloads, and verifies the decoded charging current and sample counters. The
archived MATLAB reference documents the [virtual CAN
channels](https://www.mathworks.com/help/releases/R2024b/vnt/ug/mathworks-virtual-channels.html)
and the [DBC message
workflow](https://www.mathworks.com/help/releases/R2024b/vnt/ug/create-and-process-messages-using-database-definitions.html).

The protocol is scoped to application-level telemetry. Arbitration, error
handling, electrical signaling and interoperability with physical CAN nodes
remain outside the virtual demonstrations. Standardized diagnostic services
are outside the Phase 1 scope.
