# Portable replay fixtures

`replay_cases.csv` is a hand-defined input sequence for C integration tests.
It exercises both current directions, all eight diagnostics, and an
undervoltage fault that clears on a healthy tail. Rows use the same input
columns as the MATLAB export. Values in this fixture are controlled inputs
for repeatable tests. `replay_invalid.csv` exercises rejection of duplicate
timestamps within a scenario.

To verify an independently generated plant dataset, run the MATLAB entry
point and pass its CSV to `bms_replay --verify`.
