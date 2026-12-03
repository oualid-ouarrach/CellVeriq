function modelPath = build_cellveriq_simulink(outputDir, battery, profile)
%BUILD_CELLVERIQ_SIMULINK Save a discrete plant with its input and configuration.
time = profile.time_s(:);
current = profile.current_a(:);
if numel(time) < 2 || numel(current) ~= numel(time) || ...
        ~isreal(time) || ~isreal(current) || any(~isfinite(time)) || ...
        any(~isfinite(current)) || time(1) ~= 0
    error('CellVeriq:SimulinkProfile', ...
        'Use finite, matched time and current vectors starting at zero.');
end
sampleTime = time(2) - time(1);
timeTolerance = 16 * eps(max(1, time(end)));
sampleGrid = (0:numel(time)-1)' * sampleTime;
if sampleTime <= 0 || any(diff(time) <= 0) || ...
        any(abs(time - sampleGrid) > timeTolerance)
    error('CellVeriq:SimulinkProfile', 'Use a uniform, positive sample interval.');
end

model = 'CellVeriqPhase1Plant';
if bdIsLoaded(model)
    error('CellVeriq:ModelLoaded', 'Close the loaded model %s before rebuilding.', model);
end
if ~isfolder(outputDir)
    mkdir(outputDir);
end
modelPath = fullfile(outputDir, [model '.slx']);

new_system(model);
cleanup = onCleanup(@() close_system(model, 0)); %#ok<NASGU>
workspace = get_param(model, 'ModelWorkspace');
assignin(workspace, 'battery', battery);
assignin(workspace, 'sampleTime', sampleTime);
assignin(workspace, 'currentProfile', [sampleGrid, current]);
set_param(model, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
    'FixedStep', num2str(sampleTime, 17), 'StopTime', num2str(sampleGrid(end), 17), ...
    'ReturnWorkspaceOutputs', 'on', 'SaveTime', 'off', 'SaveOutput', 'off');

block(model, 'Sources/From Workspace', 'Current profile', [35 141 150 179], ...
    'VariableName', 'currentProfile', 'SampleTime', 'sampleTime', ...
    'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value');
charge = subsystem(model, 'Charge balance', [230 48 370 104]);
electrical = subsystem(model, 'Electrical ECM', [435 124 570 196]);
thermal = subsystem(model, 'Cell thermal plant', [655 255 805 323]);
build_charge_balance(charge);
build_electrical_ecm(electrical);
build_thermal_plant(thermal);

sum_block(model, 'Sum cell SOC', [438 40 463 70], '+');
gain(model, 'Mean cell SOC', [522 40 582 72], '1 / battery.cellCount');
sum_block(model, 'Sum cell voltages', [668 132 700 160], '+');
block(model, 'Math Operations/MinMax', 'Hottest cell', [866 261 918 291], ...
    'Function', 'max', 'Inputs', '1');

log_signal(model, 'Pack current', [225 358 348 389], 'current_a');
log_signal(model, 'Cell SOC', [464 85 594 113], 'cell_soc');
log_signal(model, 'Reference SOC', [662 41 798 70], 'soc_ref');
log_signal(model, 'Pack voltage', [867 130 1002 160], 'pack_voltage_v');
log_signal(model, 'Cell voltages', [662 174 804 204], 'cell_voltage_v');
log_signal(model, 'Cell polarization', [662 215 804 245], 'cell_polarization_v');
log_signal(model, 'Pack temperature', [995 259 1121 290], 'pack_temp_c');
log_signal(model, 'Cell temperatures', [867 307 1009 337], 'cell_temp_c');

connect(model, 'Current profile/1', 'Electrical ECM/1', 'I pack (A)');
connect(model, 'Current profile/1', 'Charge balance/1');
connect(model, 'Current profile/1', 'Cell thermal plant/1');
connect(model, 'Current profile/1', 'Pack current/1');
connect(model, 'Charge balance/1', 'Sum cell SOC/1');
connect(model, 'Sum cell SOC/1', 'Mean cell SOC/1');
connect(model, 'Charge balance/1', 'Cell SOC/1');
connect(model, 'Charge balance/1', 'Electrical ECM/2');
connect(model, 'Mean cell SOC/1', 'Reference SOC/1');
connect(model, 'Electrical ECM/1', 'Sum cell voltages/1');
connect(model, 'Electrical ECM/1', 'Cell voltages/1');
connect(model, 'Sum cell voltages/1', 'Pack voltage/1');
connect(model, 'Electrical ECM/2', 'Cell thermal plant/2');
connect(model, 'Electrical ECM/2', 'Cell polarization/1');
connect(model, 'Cell thermal plant/1', 'Hottest cell/1');
connect(model, 'Cell thermal plant/1', 'Cell temperatures/1');
connect(model, 'Hottest cell/1', 'Pack temperature/1');

heading = Simulink.Annotation(model, 'CellVeriq 4S1P | Positive current discharges the pack');
heading.Position = [38 12 760 31];
heading.FontSize = 13;
save_system(model, modelPath);
end

function build_charge_balance(system)
inport(system, 'Pack current A', [30 55 60 69], 1);
gain(system, 'SOC increment', [115 42 220 82], ...
    '-sampleTime ./ (3600 .* battery.capacityAh)');
sum_block(system, 'Next SOC', [260 50 285 83], '++');
block(system, 'Discontinuities/Saturation', 'Limit SOC', [325 47 378 86], ...
    'UpperLimit', '1', 'LowerLimit', '0');
delay(system, 'Cell SOC k', [420 47 470 86], 'battery.initialSoc');
outport(system, 'Cell SOC', [538 59 568 73], 1);

connect(system, 'Pack current A/1', 'SOC increment/1');
connect(system, 'SOC increment/1', 'Next SOC/1');
connect(system, 'Next SOC/1', 'Limit SOC/1');
connect(system, 'Limit SOC/1', 'Cell SOC k/1');
connect(system, 'Cell SOC k/1', 'Cell SOC/1');
connect(system, 'Cell SOC k/1', 'Next SOC/2');
end

function build_electrical_ecm(system)
inport(system, 'Pack current A', [30 153 60 167], 1);
inport(system, 'Cell SOC', [30 49 60 63], 2);
block(system, 'Lookup Tables/1-D Lookup Table', 'OCV versus SOC', [118 35 214 78], ...
    'Table', 'battery.ocvV', 'BreakpointsForDimension1', 'battery.ocvSoc', ...
    'InterpMethod', 'Linear point-slope', 'ExtrapMethod', 'Clip');
gain(system, 'Ohmic drop', [120 99 208 130], 'battery.r0Ohm');

gain(system, 'RC driven term', [120 169 235 208], ...
    'battery.r1Ohm .* (-expm1(-sampleTime ./ (battery.r1Ohm .* battery.c1F)))');
sum_block(system, 'Next polarization', [283 173 309 208], '++');
delay(system, 'Polarization k', [364 169 428 211], '0 .* battery.r1Ohm');
gain(system, 'RC retained term', [239 250 355 286], ...
    'exp(-sampleTime ./ (battery.r1Ohm .* battery.c1F))');
sum_block(system, 'Terminal voltage', [488 56 515 107], '+--');
outport(system, 'Cell voltages V', [585 75 615 89], 1);
outport(system, 'Cell polarization V', [585 183 615 197], 2);

connect(system, 'Cell SOC/1', 'OCV versus SOC/1');
connect(system, 'Pack current A/1', 'Ohmic drop/1');
connect(system, 'Pack current A/1', 'RC driven term/1');
connect(system, 'RC driven term/1', 'Next polarization/1');
connect(system, 'Next polarization/1', 'Polarization k/1');
connect(system, 'Polarization k/1', 'RC retained term/1');
connect(system, 'RC retained term/1', 'Next polarization/2');
connect(system, 'OCV versus SOC/1', 'Terminal voltage/1');
connect(system, 'Ohmic drop/1', 'Terminal voltage/2');
connect(system, 'Polarization k/1', 'Terminal voltage/3');
connect(system, 'Terminal voltage/1', 'Cell voltages V/1');
connect(system, 'Polarization k/1', 'Cell polarization V/1');
end

function build_thermal_plant(system)
inport(system, 'Pack current A', [30 54 60 68], 1);
inport(system, 'Cell polarization V', [30 124 60 138], 2);
square_block(system, 'Current squared', [114 45 167 77]);
square_block(system, 'Polarization squared', [114 115 167 147]);
gain(system, 'Ohmic heating', [220 45 300 77], 'battery.r0Ohm');
gain(system, 'Polarization heating', [220 115 300 147], '1 ./ battery.r1Ohm');
sum_block(system, 'Cell heating W', [353 66 378 111], '++');

decayExponent = '-sampleTime ./ (battery.thermalResistanceKPerW .* battery.thermalCapacityJPerK)';
gain(system, 'Heating contribution', [424 69 527 108], ...
    ['battery.thermalResistanceKPerW .* (-expm1(' decayExponent '))']);
sum_block(system, 'Next rise K', [574 75 601 109], '++');
delay(system, 'Cell rise k', [650 71 708 111], 'battery.initialTempC - battery.ambientTempC');
gain(system, 'Retained temperature rise', [532 160 648 196], ...
    ['exp(' decayExponent ')']);
block(system, 'Math Operations/Bias', 'Add ambient', [758 73 825 109], ...
    'Bias', 'battery.ambientTempC');
outport(system, 'Cell temperatures C', [890 84 920 98], 1);

connect(system, 'Pack current A/1', 'Current squared/1');
connect(system, 'Cell polarization V/1', 'Polarization squared/1');
connect(system, 'Current squared/1', 'Ohmic heating/1');
connect(system, 'Polarization squared/1', 'Polarization heating/1');
connect(system, 'Ohmic heating/1', 'Cell heating W/1');
connect(system, 'Polarization heating/1', 'Cell heating W/2');
connect(system, 'Cell heating W/1', 'Heating contribution/1');
connect(system, 'Heating contribution/1', 'Next rise K/1');
connect(system, 'Next rise K/1', 'Cell rise k/1');
connect(system, 'Cell rise k/1', 'Retained temperature rise/1');
connect(system, 'Retained temperature rise/1', 'Next rise K/2');
connect(system, 'Cell rise k/1', 'Add ambient/1');
connect(system, 'Add ambient/1', 'Cell temperatures C/1');
end

function path = subsystem(parent, name, position)
path = block(parent, 'Ports & Subsystems/Subsystem', name, position);
Simulink.SubSystem.deleteContents(path);
end

function inport(parent, name, position, port)
block(parent, 'Ports & Subsystems/In1', name, position, 'Port', num2str(port));
end

function outport(parent, name, position, port)
block(parent, 'Ports & Subsystems/Out1', name, position, 'Port', num2str(port));
end

function gain(parent, name, position, value)
block(parent, 'Math Operations/Gain', name, position, 'Gain', value, ...
    'Multiplication', 'Element-wise(K.*u)');
end

function sum_block(parent, name, position, signs)
block(parent, 'Math Operations/Sum', name, position, 'Inputs', signs, 'IconShape', 'rectangular');
end

function square_block(parent, name, position)
block(parent, 'Math Operations/Math Function', name, position, 'Operator', 'square');
end

function delay(parent, name, position, initial)
block(parent, 'Discrete/Unit Delay', name, position, ...
    'InitialCondition', initial, 'SampleTime', 'sampleTime');
end

function log_signal(parent, name, position, variable)
block(parent, 'Sinks/To Workspace', name, position, ...
    'VariableName', variable, 'SaveFormat', 'Timeseries', 'MaxDataPoints', 'inf');
end

function path = block(parent, libraryPath, name, position, varargin)
path = [parent '/' name];
add_block(['simulink/' libraryPath], path, 'Position', position, varargin{:});
end

function connect(parent, source, destination, name)
line = add_line(parent, source, destination, 'autorouting', 'on');
if nargin == 4
    set_param(line, 'Name', name);
end
end
