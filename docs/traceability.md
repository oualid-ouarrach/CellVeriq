# Requirements traceability

CTest names identify commands registered in the root CMake configuration.
MATLAB entries are executable local checks or named inspection steps. See
[verification-plan.md](verification-plan.md) for the tool-dependent procedure.

| Requirement | Verification | Evidence |
| --- | --- | --- |
| CVQ-MOD-01 | `verify_battery_matlab` | MATLAB numerical checks |
| CVQ-MOD-02 | `verify_battery_matlab`, `run_phase1` diagnostic plots | MATLAB numerical checks and figures |
| CVQ-MOD-03 | `run_phase1`, Simulink model and numerical comparison | MATLAB trajectory comparison and generated model |
| CVQ-MOD-04 | `run_phase1`, Simscape model and numerical comparison | MATLAB trajectory comparison and generated model |
| CVQ-BMS-01 | `bms_unit` | Valid and invalid initialization and API input handling |
| CVQ-BMS-02 | `bms_unit`, `replay_integration` | Numerical SOC checks, saturation and directional trends |
| CVQ-BMS-03 | `bms_unit`, `replay_integration` | Threshold checks and expected confirmed fault bits |
| CVQ-BMS-04 | `bms_unit`, `replay_integration` | Invalid data, offset, held channel and SOC freeze checks |
| CVQ-BMS-05 | `bms_unit`, `replay_integration` | Pending and active masks, debounce, hysteresis and recovery |
| CVQ-BMS-06 | `bms_unit`, `replay_integration` | Immediate directional inhibit and both permissions on recovery |
| CVQ-CAN-01 | `can_unit`, `replay_integration` | Byte-level fixtures, boundary values and four-message round trips |
| CVQ-CAN-02 | `can_unit`, `can_dbc_contract` (optional) | Malformed frame rejection and independent DBC interpretation |
| CVQ-CAN-03 | `can_virtual_loopback` (optional), `demo_vcan.py --interface vcan0`, `demo_can_matlab` | Userspace, SocketCAN and MATLAB virtual receive checks |
| CVQ-VER-01 | `verify_battery_matlab`, inspect `phase1_samples.csv` | Scenario checks, exported schema and label inspection |
| CVQ-VER-02 | `replay_integration`, `replay_rejects_bad_csv`, `replay_exported_dataset` (optional) | C fixture, malformed input and locally generated numerical inputs |
| CVQ-VER-03 | `run_phase1`, inspect `phase1_status.txt` and both PNGs | R2024b execution log and diagnostic plots |
| CVQ-VER-04 | `run_phase1`, Stateflow reference generation, inspect chart transitions | Generated reference chart and comparison with `docs/firmware.md` |
