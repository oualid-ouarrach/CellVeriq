# CellVeriq

CellVeriq is a simulation-based battery monitoring and diagnostics project for
a 4S1P lithium-ion pack. Phase 1 provides a deterministic MATLAB reference
plant, a portable C99 BMS, an application-level Classic CAN interface, and a
dataset and replay workflow for verification.

```mermaid
flowchart LR
    A["Current profiles and cell parameters"] --> B["4S1P battery plant"]
    B --> C["Plant truth and sensor fault injection"]
    C --> D["CSV scenarios with measurements and labels"]
    D --> E["C99 firmware replay"]
    E --> F["SOC, state, faults and permissions"]
    F --> G["Classic CAN frames and DBC"]
    B -. "Trajectory comparison" .- H["Generated Simulink and Simscape models"]
```

The plant uses a first-order equivalent circuit, interpolated OCV, one RC
polarization branch per cell, and a lumped thermal model. Current is positive
during discharge and negative during charging. The pack voltage is the sum
of the four cell terminal voltages, pack temperature is the hottest cell,
and pack reference SOC is the mean of the cell SOCs.

The firmware accepts measured cell voltages, independent pack voltage,
current, temperature and sample validity. It performs Coulomb Counting,
evaluates eight fault bits with time debounce and recovery, and publishes
NORMAL, WARNING or FAULT plus simulated charge and discharge permissions.
The C core is the executable definition of these decisions. The generated
Stateflow chart illustrates state selection from the masks.

## Portable build and tests

Use CMake 3.16 or newer and a C compiler with C99 support. On Windows use a
Visual Studio Developer PowerShell or a configured CMake compiler generator.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release
ctest --test-dir build -C Release --output-on-failure
```

The four default tests cover the firmware, CAN serialization, scenario replay
and rejection of a malformed replay input. To add the independent DBC check and
userspace virtual loopback, use Python 3.10 or newer and run
the following from the repository root.

```sh
python -m pip install -r requirements-dev.txt
cmake -S . -B build -DCELLVERIQ_CHECK_DBC=ON -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release
ctest --test-dir build -C Release --output-on-failure
```

CTest can also run `bms_replay --verify` on the MATLAB export when
`CELLVERIQ_REPLAY_DATASET` points to the CSV. The Linux virtual bus demo and
Windows MATLAB virtual bus demo are documented in the CAN specification.

## MATLAB R2024b

Set the MATLAB **Current Folder** to the repository root on Windows 11 and run
the following commands.

```matlab
report = run_phase1;
struct2table(report.steps)
assert(~report.failed && ~report.skipped)
```

The entry point checks APIs and licenses, simulates the scenarios, exports
`artifacts/phase1/phase1_samples.csv`, plots the results, and reports model
generation and comparison results in `artifacts/phase1/phase1_status.txt`.
Simulink, Stateflow and Simscape stages run when their required capabilities
are available. See the [verification plan](docs/verification-plan.md) for
the full procedure, MATLAB CAN demo, dataset replay and screenshot checklist.

## Repository layout

| Path | Contents |
| --- | --- |
| `firmware/include/`, `firmware/src/` | C99 monitor and CAN codecs |
| `models/matlab/` | Battery configuration and discrete reference ECM |
| `models/simulink/` | Plant and Stateflow model generators |
| `models/simscape/` | Series physical network components and generator |
| `simulation/` | Fault scenarios, CSV export, plots and C replay harness |
| `communication/can/` | DBC, reference frames, DBC checker and virtual demos |
| `tests/` | Unit tests, MATLAB numerical checks and replay fixtures |
| `scripts/` | Local portable verification entry points |
| `docs/` | Engineering specifications, requirements and verification |
| `.github/workflows/` | Portable CI on Linux and Windows |

## Verification and limits

Local verification on Windows 11 (3 December 2026, MATLAB R2024b):

| Check | Result |
| --- | --- |
| Portable CTest suite with DBC and exported dataset replay | 7/7 passed |
| MATLAB numerical and model validation stages | 7/7 passed |
| Deterministic scenarios | 11 scenarios, 520 samples |
| MATLAB virtual CAN | 20 frames verified across 5 snapshots |

The local runs used the Stateflow initialization and CAN payload verification
fixes in local validation revision `6a4888c`. The Simscape run passed with ExternalAccess
warnings; see [local verification notes](docs/local-validation.md).

### Battery plant and diagnostic scenarios

![Simulink battery reference plant](docs/images/simulink-plant.png)

![Charge and discharge reference trajectories](docs/images/normal-operation.png)

![Fault stimuli and ground-truth labels](docs/images/fault-scenarios.png)

The fault plots show injected reference labels, not machine learning predictions.
The [local verification notes](docs/local-validation.md) also include the
Simscape network, Stateflow chart, CAN demonstration and test results.

The CAN protocol is an application-level specification for standard-ID Classic
CAN. Physical CAN validation and UDS are outside Phase 1. Generated models,
CSV exports and build outputs can be reproduced locally; they are not included
in this documentation update.

Model parameters are illustrative. The plant omits cell aging, balancing,
contactor and charger dynamics, and thermal coupling. The SOC estimate
requires a configured initial value and accumulates current sensor bias and
capacity error. A dependable safety implementation would also require
hardware feedback and target-specific verification. This project exercises
simulated permissions.

The plant applies each current command over the interval starting at its
timestamp. The firmware integrates the sample provided for the interval
ending at its timestamp. At step changes this can shift one interval of
charge between samples. The firmware also suspends integration during
measurement-integrity faults. The Phase 1 replay checks behavior and SOC
direction. Time-aligned estimator accuracy and closed-loop SIL are Phase 2
work, alongside dataset validation, feature engineering and advisory Random
Forest evaluation, expanded fault cases and measured coverage.

## Engineering references

- [Battery plant](docs/battery-model.md) and [dataset schema](docs/datasets.md)
- [Simulink and Stateflow generators](docs/simulink-model.md) and [Simscape circuit](docs/simscape-model.md)
- [Firmware interface and diagnostic behavior](docs/firmware.md)
- [CAN message specification](docs/can.md)
- [Requirements](docs/requirements.md), [traceability](docs/traceability.md), and [verification plan](docs/verification-plan.md)

