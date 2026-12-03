# Simulink plant and Stateflow mode reference

Run `run_phase1` in MATLAB R2024b from the repository root. It generates the
SLX files locally, runs the supported models and reports the execution status.

## Discrete 4S1P plant

`build_cellveriq_simulink(outputDir, battery, profile)` saves
`CellVeriqPhase1Plant.slx`. The model workspace stores the parameters from
`phase1_battery_config` and the current schedule as `[time_s, current_a]`.
Use a finite, uniform schedule starting at zero. Regenerate the model if the
sample interval, final time or input profile changes.

The **Charge balance**, **Electrical ECM** and **Cell thermal plant**
subsystems operate on four cells in series. Their internal blocks expose the
charge saturation, OCV lookup and one-sample delays for charge, polarization and
thermal state. Each state update uses the current and state from the preceding
sample. The electrical output uses the current at the same sample as the logged
voltage. Pack voltage sums the terminal voltages. Pack temperature is the
hottest cell, and reference SOC is the arithmetic mean of the cell SOCs.

`build_and_verify_simulink(outputDir, battery, profile, plant)` also runs
the generated model. It checks the time grid and all eight outputs against the
deterministic MATLAB plant for the supplied scenario. Tolerance is
`1e-9` in each signal's native unit. This check covers plant model agreement.
Firmware and sensor injection are outside the generated plant.

## Stateflow operating mode

`build_stateflow_reference(outputDir)` saves `CellVeriqModeReference.slx`
and checks the result with a built-in eight-sample mask sequence that visits all
six directed transitions. Open **Operating mode** to see the states and guards.
Input `active` and `pending` are uint32 masks supplied by the BMS diagnostic
interface. At each chart tick, the mode depends on the masks.

| Condition | State | uint8 output |
| --- | --- | --- |
| Active mask is nonzero | FAULT | 2 |
| Active mask is zero and pending mask is nonzero | WARNING | 1 |
| Active and pending masks are both zero | NORMAL | 0 |

The chart uses a one-second sample interval for the demonstration. The C core
implements measurement checks, debounce, hysteresis, recovery and permissions.
The Stateflow model illustrates the resulting mode changes from external masks.

For the local record, capture the plant top level with the three subsystems,
the Electrical ECM with the lookup and polarization feedback visible, and the
completed Stateflow chart. Use the run report to associate the screenshots with
an actual MATLAB execution.
