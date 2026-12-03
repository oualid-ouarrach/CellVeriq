# Phase 1 simulation datasets

`run_phase1` exports `phase1_samples.csv` in the selected artifact folder after the numerical scenarios run. The file contains 520 rows across 11 deterministic scenarios. Each scenario starts at `time_s = 0` with a 1 s sample period. Normal scenarios run through 79 s, and fault scenarios run through 39 s. The column header and sample order are stable. There is no random input or timestamp metadata.

## Replay input and labels

| Ordered column | Meaning |
| --- | --- |
| `scenario_id` | Scenario key. Rows for each key are contiguous. |
| `time_s` | Time in seconds since scenario start. |
| `initial_soc_ref` | Initial arithmetic-mean cell SOC, fraction from 0 to 1. |
| `meas_current_a` | Measured series current in A. Positive is discharge. In the invalid interval the token is `NaN`. |
| `meas_cell_v1_v` through `meas_cell_v4_v` | Measured terminal voltage for cells 1 through 4, in V. |
| `meas_pack_v` | Pack terminal voltage measurement, in V. It uses an independent ideal channel in this simulation. |
| `meas_temp_c` | Simulated measured maximum cell temperature, in °C. |
| `meas_sensors_valid` | Acquisition flag, `1` for available source data and `0` for the invalid-current injection. Plausibility violations can have a flag of 1. |
| `fault_label` | Active physical condition or sensor injection, or `none`. The C replay uses this label for verification. |
| `fault_source` | `physical`, `sensor`, or `none`. |
| `affected_cell` | One-based cell index where specific, or `0` for pack-wide conditions or a healthy row. |

The remaining columns hold ideal plant signals. Their order is `true_current_a`, `true_cell_v1_v` through `true_cell_v4_v`, `true_pack_v`, `true_temp_c`, `true_soc_ref`, `true_cell_soc1` through `true_cell_soc4`, and `true_cell_temp1_c` through `true_cell_temp4_c`. The voltage, current and temperature units match the measured data. All true SOC values are fractions.

The samples represent plant and acquisition inputs. Firmware state can lag the ground-truth conditions because the core debounces assertion and recovery. Rows at the first instant of a current step use the new current for terminal voltage and the SOC, polarization and temperature states accumulated at the preceding input. The C estimator applies each new reading to the elapsed interval. Thus, its SOC may differ from the left-held plant reference by one sample's charge at a step, and it holds its estimate when acquisition is invalid or implausible. Sensor faults modify only acquisition data. Physical cases apply a true operating excursion and expose it through their unchanged sensor channels.

## Scenario definitions

| Scenario ID | Stimulus and ground truth |
| --- | --- |
| `normal_charge` | Three charge levels between −1.25 and −2.75 A, with rest before and after. All rows are labelled `none`. |
| `normal_discharge` | Three discharge levels between +1.50 and +4.50 A, with rest before and after. All rows are labelled `none`. |
| `cell_undervoltage` | Cell 1 begins at 3.4% SOC with R0 increased to 60 mΩ. A +6.20 A load from 8 s causes a low terminal voltage. |
| `cell_overvoltage` | Cell 2 begins at 96.6% SOC. A −2.30 A charge step from 8 to 19 s raises its terminal voltage. |
| `discharge_overcurrent` | The plant sees +9.20 A from 8 to 19 s. |
| `charge_overcurrent` | The plant sees −5.20 A from 8 to 19 s. |
| `overtemperature` | Cell 3 starts at 58.5 °C and cools toward 25 °C with +1.00 A pack current. Rows at or above 55 °C carry the fault label. |
| `invalid_measurement` | From 8 to 19 s, the measured current is `NaN` and the acquisition flag is 0. The plant continues at +1.20 A. |
| `sensor_offset` | From 8 to 19 s, cell channel 2 reads +0.30 V above truth. The separate pack channel follows true pack voltage. |
| `sensor_stuck` | From 8 to 19 s, cell channel 2 holds the last good sample at 7 s. The +1.00 A to +4.30 A load step excites its changing peers and the pack-to-cell voltage residual. |
| `fault_recovery` | The cell-1 undervoltage stimulus is applied from 8 to 19 s. The return to rest at 20 s restores voltage above the firmware release threshold, leaving a healthy tail for recovery checks. Active rows carry `cell_undervoltage`. |

These data are a small Phase 1 verification set. Before training a classifier, Phase 2 needs a larger set of independent operating cases, variability and fault severities. Future splits need to group complete scenarios and related parameter sweeps to avoid leaking adjacent samples across training and evaluation. Exclude stimulus identifiers, ground-truth columns and labels from model inputs.
