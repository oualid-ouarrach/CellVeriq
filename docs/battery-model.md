# Battery reference model

The model represents four lithium-ion cells in series and one parallel branch. All cells carry the same terminal current. Positive current discharges the pack and negative current charges it. Cell voltages sum to pack voltage. The pack temperature output is the maximum cell temperature, and pack reference SOC is the arithmetic mean of the four cell SOC values. Pack SOC is expressed as a fraction in the interval [0, 1]. The lowest- or highest-voltage cell can limit usable energy at either end of the pack operating range.

## Parameters and operating limits

`phase1_battery_config.m` defines a shared OCV lookup table and one row of parameters per cell. The example represents an illustrative 3 Ah cell class. Values were chosen for reproducible engineering exercises and have no calibration to a cell part number.

| Parameter | Nominal value |
| --- | --- |
| Topology | 4S1P |
| Cell capacity | 3 Ah each |
| Initial cell SOC | 0.65 each |
| OCV over the SOC range | 2.90–4.18 V, piecewise linear |
| Ohmic resistance R0 | 40, 41, 39, 40 mΩ |
| Polarization branch R1, C1 | 15 mΩ and 1500 F per cell |
| Polarization time constant | 22.5 s |
| Cell thermal capacity Cth | 65 J/K |
| Cell-to-ambient thermal resistance Rth | 7 K/W |
| Initial and ambient temperature | 25 °C each |
| Illustrative detection thresholds | 2.80 V undervoltage, 4.20 V overvoltage, +8 A discharge, −4 A charge, 55 °C overtemperature |

The voltage limits apply to loaded cell voltage. The scenario profiles deliberately cross those limits to exercise monitoring. Open-loop plant inputs remain under scenario control throughout the run. Change capacity, initial SOC, resistance, or thermal values in the configuration to model cell variation. A scenario can override individual cells, for example a low-SOC cell with elevated resistance that crosses the undervoltage threshold under load.

## Equations and sample convention

For each cell, let `z` be SOC, `Q` capacity in Ah, `vp` the RC polarization voltage, `I` the series current in A, `T` cell temperature, and `Ta` ambient temperature. Terminal voltage and heat are

```text
V = OCV(z) - I R0 - vp
Pheat = I² R0 + vp² / R1
```

The continuous rates are

```text
dz/dt  = -I / (3600 Q)
dvp/dt = (I R1 - vp) / (R1 C1)
dT/dt  = (Pheat - (T - Ta) / Rth) / Cth
```

At time zero, the voltage includes the instantaneous ohmic drop and the initial polarization is zero. At every sample, the model emits the states and uses that sample's current to calculate terminal voltage. It holds that current over the next interval. SOC uses the exact charge change for that hold with saturation at 0 and 1. The RC state uses its exact exponential step. Thermal integration holds heat at its left-endpoint value and uses the exact first-order update for that held heat. CSV rows are sampled at 1 s. The standalone numerical function also accepts nonuniform increasing times starting at zero.

To explore a simple independent profile in MATLAB R2024b from the repository root,

```matlab
addpath(fullfile(pwd, 'models', 'matlab'))
config = phase1_battery_config();
config.initialSoc(4) = 0.55;
time_s = (0:60).';
current_a = 2 * (time_s >= 5 & time_s < 45);
plant = simulate_battery(config, time_s, current_a);
plot(plant.time_s, plant.cell_voltage_v), grid on
xlabel('Time (s)'), ylabel('Cell voltage (V)')
```

The numerical model uses MATLAB directly. The generated Simulink reference exposes the same stages with signal lines and subsystems. The Simscape pack uses physical electrical and thermal connections and a continuous model. Its local comparison procedure accounts for the sample hold used by the numerical reference.

The model assumes unity charge efficiency, constant resistance and capacity, an equilibrium OCV curve, one lumped thermal node per cell, independent ambient cooling, and no cell balancing. It omits aging, temperature-dependent electrochemistry, and cell-to-cell heat transfer. These parameters and limits are suitable for the simulation exercises. Hardware safety limits require cell data and independent validation.
