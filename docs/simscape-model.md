# Physical battery circuit

`build_cellveriq_simscape` generates `cellveriq_simscape.slx` and the companion `cellveriq_physical_lib.slx` in the requested output directory. Four Simscape electrical components connect in series across an ideal bidirectional current load. The circuit uses one electrical reference and one Solver Configuration block. It runs with MATLAB, Simulink and base Simscape. The component source lives in `models/simscape/+cellveriq_physical`.

Positive current leaves the positive terminal of each cell and enters the load. Each cell solves terminal voltage, SOC, RC polarization voltage and lumped temperature using the same parameters as the [mathematical battery model](battery-model.md). The RC branch's dissipated power and the ohmic dissipation heat the lumped cell state. The physical solver integrates that heat continuously. The mathematical reference holds sampled polarization heat constant over each time step.

Open the generated model to inspect the four cell blocks, current load and Pack telemetry subsystem. The subsystem emits all cell voltages, pack voltage measured across the current load terminals, series current, the hottest cell temperature and the mean cell SOC. Each cell's raw logging vector contains voltage in V, temperature in °C, fractional SOC, polarization voltage in V and signed current in A, in that order.

From the repository root in MATLAB R2024b, the standalone local check is:

```matlab
addpath(fullfile(pwd, 'models', 'matlab'), fullfile(pwd, 'models', 'simscape'));
config = phase1_battery_config();
physicalFolder = fullfile(pwd, 'artifacts', 'simscape');
modelPath = build_cellveriq_simscape(physicalFolder, config);
errors = validate_cellveriq_simscape(modelPath, config)
addpath(physicalFolder);
open_system(modelPath);
```

Keep the component source folder and generated library directory on the MATLAB path when reopening the saved model in a new session. The checked profile cycles through rest, 3 A discharge, 2 A charge and rest. The validator compares cell and pack signals with the mathematical reference on a 50 ms grid. It also checks Kirchhoff's voltage law by comparing measured pack voltage with the sum of the four separate cell measurements. Feedthrough comparisons with the reference skip the three switching instants to allow either side of a solver event. The thermal tolerance accounts for both numerical error and the mathematical model's sampled heat input. The profile assumes nominal SOC away from the saturation bounds. The current source is ideal, ambient temperature is fixed per cell and cell-to-cell thermal coupling is outside this model.

MATLAB build and simulation remain pending local execution. The generator uses the R2024b `sscbuild` API and physical port handles with `add_line`. Its components use domain nodes, conserved current branches and Simscape Language `tablelookup`. [R2024b sscbuild](https://www.mathworks.com/help/releases/R2024b/simscape/ref/sscbuild.html) · [MathWorks physical port guidance](https://www.mathworks.com/matlabcentral/answers/1851768-how-can-i-create-a-simscape-model-programmatically-using-matlab#answer_1100693) · [R2024b tablelookup](https://www.mathworks.com/help/releases/R2024b/simscape/lang/tablelookup.html)
