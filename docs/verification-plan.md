# Phase 1 verification

## Portable checks

Run the CMake/CTest commands in the [README](../README.md). The standard suite
exercises the firmware, byte-level CAN codec, fixture replay, and malformed CSV
handling. Set `CELLVERIQ_CHECK_DBC=ON` with the development requirements installed
to add an independent DBC comparison and a userspace virtual loopback. The
configured GitHub Actions job covers
Ubuntu and Windows. A GitHub job run requires publication to the remote.

The replay fixture uses explicit inputs and carries all mandatory CSV fields.
`bms_replay --verify` requires all 11 scenarios, validates expected fault bits
during the labelled window, checks that the normal cases never enter WARNING or
FAULT, checks opposing SOC trends, and checks that the recovery scenario finishes
with both permissions restored. It exercises all four codecs at each step.
`bms_replay DATASET.csv` runs the same parsing, firmware and codec path without
asserting this specific scenario catalog. For unknown CSV files, require the
documented replay header and order, a time-zero first row for each scenario
segment, and strictly increasing time within the segment. Ground-truth columns
after the replay prefix are optional for C replay.

Run the Linux SocketCAN demonstration on a host configured for `vcan`. Run
`demo_can_matlab` on the Windows MATLAB host with Vehicle Network Toolbox. Both
exercises use simulated messages. The portable tests and virtual transports
have no hardware timing, controller or transceiver coverage.

## Windows 11 and MATLAB R2024b

1. In MATLAB, set **Current Folder** to the repository root. Confirm Simulink,
   Stateflow, Simscape and Vehicle Network Toolbox are visible to the intended
   R2024b installation. The numerical model needs base MATLAB.
2. Run these commands in the MATLAB Command Window.

   ```matlab
   report = run_phase1;
   struct2table(report.steps)
   assert(~report.failed, 'Review artifacts/phase1/phase1_status.txt')
   ```

   A skipped stage records its missing API, license, or dependency. For
   unattended strict verification from the repository root, use
   `matlab -batch "r=run_phase1; assert(~r.failed && ~r.skipped)"`.
3. Inspect `artifacts/phase1/phase1_status.txt`, `battery_normal.png`,
   `battery_faults.png` and `phase1_samples.csv`. For stages that pass, open
   the corresponding diagrams in MATLAB.

   ```matlab
   out = report.output_dir;
   open_system(fullfile(out,'CellVeriqPhase1Plant.slx'))
   open_system(fullfile(out,'CellVeriqModeReference.slx'))
   addpath(fullfile(pwd,'models','simscape'));
   load_system(fullfile(out,'cellveriq_physical_lib.slx'))
   open_system(fullfile(out,'cellveriq_simscape.slx'))
   ```

   Use `report.simulink_result` and
   `report.simscape_errors` for trajectory comparison details when present.
4. Run the Vehicle Network Toolbox virtual bus separately.

   ```matlab
   addpath(fullfile(pwd,'communication','can'));
   rx = demo_can_matlab();
   ```
5. From PowerShell at the repository root, replay the actual generated CSV.
   The assertions use the same versioned firmware as the C unit tests.

   ```powershell
   cmake -S . -B build -DCELLVERIQ_REPLAY_DATASET=artifacts/phase1/phase1_samples.csv
   cmake --build build --config Release
   ctest --test-dir build -C Release --output-on-failure
   ```

### Screenshot checklist

Capture these after the associated MATLAB stage completes successfully.

- The Command Window with MATLAB R2024b, the capability report and the stage results.
- The top-level generated Simulink plant diagram and one cell subsystem.
- The physical four-cell Simscape network and the comparison results.
- The normal and fault figures, including the sensor offset, stuck reading and recovery.
- The Stateflow reference chart and the Vehicle Network Toolbox receives.

Preserve the generated CSV and text status report with the screenshots. None are
checked in. The CSV replay is a one-way offline test. Closed-loop equivalence
with compiled code executing in Simulink, timing on an embedded target,
requirements coverage and physical CAN testing remain separate verification
activities.

## Phase 2 boundary

- Validate dataset quality, build features and split training and evaluation
  by complete scenario runs to prevent leakage.
- Train and evaluate a Random Forest for advisory anomaly classification while
  keeping permission and protection decisions in deterministic firmware.
- Integrate the MATLAB/Simulink plant and embedded C and perform genuine SIL.
- Expand fault cases, acquire measured coverage, and complete traceability and
  engineering evidence for the integrated system.
