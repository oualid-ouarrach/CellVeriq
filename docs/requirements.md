# Phase 1 requirements

Scope is the illustrative 4S1P pack and its application-level monitor. Current is
positive during discharge. Voltage is expressed in V, current in A,
temperature in °C, time in seconds, and internal SOC as a fraction.

| ID | Requirement |
| --- | --- |
| CVQ-MOD-01 | Simulate four series cells with a shared pack current, configurable cell capacity and initial SOC, interpolated OCV, ohmic drop, first-order RC polarization, and a lumped thermal state. |
| CVQ-MOD-02 | Provide four cell voltages, pack voltage/current, maximum cell temperature, and mean cell reference SOC for repeatable charge and discharge profiles. |
| CVQ-MOD-03 | Generate a readable Simulink model and check its outputs against the discrete MATLAB reference. |
| CVQ-MOD-04 | Generate a Simscape network with four series cells, controlled current, and physical pack-voltage measurement. Compare its trajectory with the numerical reference within declared tolerances. |
| CVQ-BMS-01 | Initialize a caller-owned C99 context from validated configuration and process samples without dynamic allocation. |
| CVQ-BMS-02 | Integrate signed measured current for Coulomb Counting and constrain the estimate to the inclusive range [0, 1]. Use the configured initial SOC and capacity. |
| CVQ-BMS-03 | Detect cell-level undervoltage and overvoltage, directional overcurrent, and overtemperature using configurable thresholds. |
| CVQ-BMS-04 | Detect invalid data, disagreement between independently measured pack voltage and the sum of measured cell voltages, and a held cell-voltage channel under detectable peer excitation. Suspend SOC updates while a data-integrity fault is present or active. |
| CVQ-BMS-05 | Apply entry debounce and healthy-time recovery to each fault. Apply documented hysteresis where a numeric release threshold is defined. Publish pending and active masks and NORMAL, WARNING, or FAULT state. |
| CVQ-BMS-06 | Inhibit the affected charge or discharge direction immediately for a detected fault. Inhibit both directions for overtemperature or a data-integrity fault. Restore permissions when the applicable recovery conditions are satisfied. |
| CVQ-CAN-01 | Encode and decode measurement, SOC/state, and diagnostic messages using standard 11-bit CAN IDs and Classic CAN payload sizes of up to eight bytes. |
| CVQ-CAN-02 | Match the published DBC scaling, units, bits, signedness, and byte order. Reject malformed frames and invalid signal inputs at the codec boundary. |
| CVQ-CAN-03 | Provide a virtual exchange for the four frames and a Vehicle Network Toolbox demo. |
| CVQ-VER-01 | Export deterministic charge, discharge, voltage/current/thermal fault, invalid, offset, stuck, and recovery scenarios with explicit physical or sensor ground truth. |
| CVQ-VER-02 | Replay exported measurements through the portable firmware, verify expected fault responses and recovery, and exercise CAN round trips from the resulting outputs. |
| CVQ-VER-03 | Provide an executable local R2024b procedure with capability and execution reporting and diagnostic plots. |
| CVQ-VER-04 | Provide a Stateflow reference for state selection, with C defining executable firmware behavior. |
