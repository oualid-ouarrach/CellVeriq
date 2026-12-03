# Portable BMS core

The C99 core processes measurements for one 4S1P pack. A caller supplies the acquisition sample, elapsed time, and RAM for the context. This interface works with a simulated source or a hardware acquisition adapter. The core shares no mutable global state and allocates no dynamic memory. Keep each context under the ownership of one scheduler task or serialize access to it.

## Interface and timing

1. Copy the defaults with `bms_config_default`. Set the configured capacity, initial SOC, diagnostic thresholds, and timing for the application.
2. Call `bms_init` once per context and check the result. Initialization clears the stored diagnostic and SOC state and rejects nonfinite or inconsistent settings. Reinitialization replaces previous state, including asserted faults.
3. Obtain the four cell voltages, the independent pack voltage, the pack current, the pack temperature, and one acquisition-quality flag in `BmsMeasurements`.
4. Call `bms_step` on each scheduler tick and consume its `BmsOutput`. The elapsed time in seconds describes the interval ending with that sample. A finite step from 0 through `max_step_s` is supported. The default maximum is 5 s, and the nominal replay interval is 1 s. A first sample with zero elapsed time initializes the stuck-sensor baseline and reports instantaneous status. Positive debounce timers and SOC remain unchanged at zero elapsed time.

Current is positive on discharge and negative on charge. Voltages are in V, current is in A, temperature is in °C, capacity is in Ah, and SOC is a fraction from 0 to 1. Acquisition must signal an unavailable or stale sample with `sensors_valid=false` and continue calling the core. A bad API call, such as a missing pointer or an uninitialized context, returns false without a new output. A bad source sample returns true with the invalid-measurement indication and both permissions inhibited.

Coulomb counting subtracts `current_a * dt_s / (3600 * capacity_ah)` from the previous SOC and saturates the result to [0, 1]. Each accepted sample represents its complete interval. SOC integration pauses for samples with invalid, implausible, or stuck data while those indications are present or active. When a data indication clears, the first interval accepted by the core contributes to the estimate. Physical limit diagnoses remain separate from SOC, and a valid measured current contributes even while a physical limit inhibits permission.

## Protection and recovery

| Bit | Diagnostic | Default assertion | Condition to start recovery | Inhibit |
| --- | --- | --- | --- | --- |
| 0 | Cell undervoltage | Any cell at or below 2.80 V | All cells above 2.85 V | Discharge |
| 1 | Cell overvoltage | Any cell at or above 4.20 V | All cells below 4.15 V | Charge |
| 2 | Discharge overcurrent | Current at or above +8.0 A | Current below +7.5 A | Discharge |
| 3 | Charge overcurrent | Current at or below −4.0 A | Current above −3.5 A | Charge |
| 4 | Overtemperature | Temperature at or above 55 °C | Temperature below 52 °C | Both |
| 5 | Invalid measurement | Acquisition flag false, bad timestamp, nonfinite or out-of-range measurement | Valid timing and source data | Both |
| 6 | Pack/cell plausibility | Absolute pack-to-cell-sum difference above 0.20 V | Difference at or below 0.15 V | Both |
| 7 | Stuck cell-voltage sensor | Cell changes by at most 1 µV while at least two peers move by at least 12 mV in the same direction and the signed pack-minus-cell-sum residual corroborates that direction by at least 12 mV | Every identified stuck channel moves more than the 1 µV threshold from its stored baseline | Both |

Every diagnostic has an independent timer. A detected but unconfirmed bit appears in `pending_faults` and inhibits its assigned direction immediately. After 2 s of continuous detection by default, it moves to `active_faults`. Clearing takes 3 s by default in the recovery band. Deassertion or renewed detection resets the relevant timer, as does an invalid sample for the other diagnostics. Active protection is held across invalid acquisition intervals. Invalid timestamps cannot contribute time to the invalid-data debounce and reset its timer. The immediate inhibit therefore still protects when a timing fault persists. Zero configured debounce or recovery gives instantaneous assertion or clearance respectively. Multiple simultaneous diagnostics combine their inhibits.

An active bit yields `FAULT`. With only pending bits the core yields `WARNING`, and with both masks clear it yields `NORMAL`. Permissions are simulated decisions and can differ by direction while a fault is pending or active. The C core owns the diagnostic and permission logic. The Stateflow reference uses the two masks as inputs and illustrates their corresponding operating states.

Broad validity bounds precede protection checks and are fixed at 0–6 V per cell, 0–24 V per pack, −500 to +500 A, and −80 to +150 °C. These inclusive bounds represent the illustrative acquisition interface. Keep threshold settings and signals appropriate for the underlying measurement chain.

## Numerical and diagnostic limitations

The model uses floating-point arithmetic, nominal capacity and unity charge efficiency. It is sensitive to timebase and current-sensor biases and omits aging, temperature-dependent capacity, and SOC correction from rested OCV. Initial SOC comes from configuration. Debounce timing resolves only to the cadence of evaluated samples. Build with finite-value checking intact because compiler settings that assume all values are finite can invalidate the NaN/Inf checks.

Stuck detection compares each channel with the measurements captured at its last observed movement. It needs independent pack voltage and electrical excitation of peer cells. It cannot detect a frozen channel at steady state, common-mode freezing, or a channel that continues to vary enough to exceed its hold tolerance. Its illustrative tolerances would need to be recalibrated for the resolution and noise of physical sensors.

The physical-limit bits describe thresholds evaluated on the supplied readings. A sensor error can also cross a physical threshold, so the firmware can report both indications. Simulation ground-truth labels identify the injected cause independently of the reported masks.
