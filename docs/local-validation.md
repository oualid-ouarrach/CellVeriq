# Phase 1 local verification

**Date:** 3 December 2026  
**Environment:** Windows 11, MATLAB R2024b, GCC 16.2.0 (MSYS2 UCRT64), CMake 4.4.3, GNU Make 4.4.1, Python 3.14.4.  
**Local validation revision:** `6a4888c` (Stateflow initialization and CAN payload verification fixes).

## Results

The initial portable suite passed 6/6 tests. After exporting the MATLAB dataset, the expanded CTest suite passed 7/7, including `replay_exported_dataset`. The MATLAB entry point passed all seven reported stages, with 11 deterministic scenarios and 520 samples. The separate Vehicle Network Toolbox demo verified 20 virtual CAN frames across five snapshots; the final sample counter was 46.

The Stateflow generator was corrected to include an unconditional final initialization branch and explicit scalar data sizes. The MATLAB CAN test was corrected to snapshot expected payload bytes numerically before subsequent updates. The assertions were retained.

Simscape model comparison passed with warnings about `ExternalAccess` being overridden to `observe` for `soc` and `temperature`. The Simscape model window also displayed five warnings; the full set was not captured, so further review is needed.

## Scope and limitations

The replay is an offline, one-way test; it does not establish closed-loop SIL equivalence or hardware timing. The reference plant uses illustrative parameters. SOC timing alignment at current steps, measured coverage, Random Forest training/evaluation, and physical CAN verification are not demonstrated by these runs. No production safety or UDS compliance is claimed.

## Captures

These images are from the local validation session. They document simulations and tests rather than physical battery measurements. The generated CSV, status report and SLX files are kept locally and reproducible using the repository instructions.

### CMake and GCC build progress

![CMake and GCC build progress](images/build-progress.png)

### Build completion and initial CTest suite

![Build completion and initial CTest suite](images/ctest-initial.png)

### Battery charge and discharge reference trajectories

![Battery charge and discharge reference trajectories](images/normal-operation.png)

### Injected fault scenarios and ground-truth labels

![Injected fault scenarios and ground-truth labels](images/fault-scenarios.png)

### Stateflow reference model interface

![Stateflow reference model interface](images/stateflow-interface.png)

### MATLAB virtual CAN verification

![MATLAB virtual CAN verification](images/matlab-virtual-can.png)

### Simulink battery reference plant

![Simulink battery reference plant](images/simulink-plant.png)

### Simscape four-cell series network

![Simscape four-cell series network](images/simscape-pack.png)

### Stateflow operating-mode reference

![Stateflow operating-mode reference](images/stateflow-modes.png)

### MATLAB validation summary

![MATLAB validation summary](images/matlab-validation.png)

### Final CTest suite with exported dataset replay

![Final CTest suite with exported dataset replay](images/ctest-final.png)

