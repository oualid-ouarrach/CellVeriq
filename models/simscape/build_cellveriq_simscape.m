function modelPath = build_cellveriq_simscape(outputDir, config)
%BUILD_CELLVERIQ_SIMSCAPE Generate the R2024b conserving 4S1P test circuit.
% The namespace source remains on the MATLAB path when the model is used.
if exist('sscbuild', 'file') == 0
    error('CellVeriq:SimscapeUnavailable', 'The R2024b sscbuild function is unavailable.');
end
simulate_battery(config, 0, 0); % Validate the shared plant configuration.

if ~isfolder(outputDir)
    [created, message] = mkdir(outputDir);
    assert(created, 'CellVeriq:OutputDirectory', '%s', message);
end
[~, directory] = fileattrib(outputDir);
outputDir = directory.Name;

modelName = 'cellveriq_simscape';
libraryName = 'cellveriq_physical_lib';
modelPath = fullfile(outputDir, [modelName '.slx']);
libraryPath = fullfile(outputDir, [libraryName '.slx']);
close_previous(modelName, modelPath);
close_previous(libraryName, libraryPath);

sourceDir = fileparts(mfilename('fullpath'));
previousDir = pwd;
restoreDir = onCleanup(@() cd(previousDir));
cd(sourceDir);
sscbuild('cellveriq_physical', '-output', fullfile(outputDir, libraryName));
clear restoreDir;

load_system('simulink');
load_system('fl_lib');
load_system('nesl_utility');
load_system(libraryPath);
new_system(modelName);
closeModel = onCleanup(@() close_system(modelName, 0)); %#ok<NASGU>
profile = [0 0; 1 3; 8 -2; 16 0; 22 0];
assignin(get_param(modelName, 'ModelWorkspace'), 'cellConfig', config);
assignin(get_param(modelName, 'ModelWorkspace'), 'currentProfile', profile);
set_param(modelName, 'StopTime', num2str(profile(end, 1)), ...
    'SolverType', 'Variable-step', 'Solver', 'ode23t', 'MaxStep', '0.05', ...
    'AbsTol', '1e-9', 'RelTol', '1e-7', 'ReturnWorkspaceOutputs', 'on');

% The upper branch draws current from the positive terminal of the cell string.
add_block('simulink/Sources/From Workspace', [modelName '/Current profile (A)'], ...
    'VariableName', 'currentProfile', 'Interpolate', 'off', 'SampleTime', '0.05', ...
    'OutputAfterFinalValue', 'Holding final value', ...
    'Position', [75 30 185 60]);
currentConverter = add_block('nesl_utility/Simulink-PS Converter', ...
    [modelName '/Current command'], 'Unit', 'A', 'FilteringAndDerivatives', 'zero', ...
    'Position', [245 30 285 60]);
loadBlock = add_block([libraryName '/Bidirectional Current Load'], ...
    [modelName '/Current load'], 'Position', [535 95 685 160]);
voltageConverter = add_block('nesl_utility/PS-Simulink Converter', ...
    [modelName '/Measured pack voltage'], 'Unit', 'V', 'Position', [715 168 755 198]);
ground = add_block('fl_lib/Electrical/Electrical Elements/Electrical Reference', ...
    [modelName '/Electrical reference'], 'Position', [1095 105 1135 145]);
solver = add_block('nesl_utility/Solver Configuration', ...
    [modelName '/Physical solver'], 'Position', [1095 35 1135 75]);
add_line(modelName, 'Current profile (A)/1', 'Current command/1', 'autorouting', 'on');
wire(modelName, only_physical_port(currentConverter), physical_port(loadBlock, 'top'));
wire(modelName, physical_port(loadBlock, 'bottom'), only_physical_port(voltageConverter));

cells = zeros(1, config.cellCount);
for k = 1:config.cellCount
    name = sprintf('Cell %d', k);
    x = 105 + 255 * (k - 1);
    cells(k) = add_block([libraryName '/Series ECM Cell'], [modelName '/' name], ...
        'Position', [x 210 x+145 290]);
    set_cell_parameters(cells(k), k);

    converterName = [name ' telemetry'];
    y = 320 + 45 * (k - 1);
    converter = add_block('nesl_utility/PS-Simulink Converter', ...
        [modelName '/' converterName], 'Unit', '1', 'VectorFormat', '1-D array', ...
        'Position', [x+85 y x+120 y+30]);
    wire(modelName, physical_port(cells(k), 'bottom'), only_physical_port(converter));
    if k > 1
        wire(modelName, physical_port(cells(k - 1), 'right'), physical_port(cells(k), 'left'));
    end
end
wire(modelName, physical_port(loadBlock, 'left'), physical_port(cells(1), 'left'));
negative = physical_port(loadBlock, 'right');
wire(modelName, negative, physical_port(cells(end), 'right'));
wire(modelName, negative, only_physical_port(ground));
wire(modelName, negative, only_physical_port(solver));

add_telemetry_outputs(modelName);
save_system(modelName, modelPath);
end

function close_previous(name, expectedPath)
if bdIsLoaded(name)
    if ~strcmpi(get_param(name, 'FileName'), expectedPath) || ...
            strcmp(get_param(name, 'Dirty'), 'on')
        error('CellVeriq:ModelInUse', 'Save and close the open "%s" before rebuilding.', name);
    end
    close_system(name, 0);
end
end

function set_cell_parameters(block, k)
set_param(block, 'capacity_as', sprintf('3600 * cellConfig.capacityAh(%d)', k), ...
    'initial_soc', sprintf('cellConfig.initialSoc(%d)', k), ...
    'ocv_soc', 'cellConfig.ocvSoc', 'ocv_v', 'cellConfig.ocvV', ...
    'series_r', sprintf('cellConfig.r0Ohm(%d)', k), ...
    'polarization_r', sprintf('cellConfig.r1Ohm(%d)', k), ...
    'polarization_c', sprintf('cellConfig.c1F(%d)', k), ...
    'thermal_c', sprintf('cellConfig.thermalCapacityJPerK(%d)', k), ...
    'thermal_r', sprintf('cellConfig.thermalResistanceKPerW(%d)', k), ...
    'ambient_temperature', sprintf('273.15 + cellConfig.ambientTempC(%d)', k), ...
    'initial_temperature', sprintf('273.15 + cellConfig.initialTempC(%d)', k));
end

function physicalPort = physical_port(block, side)
% Select annotated left, right, top or bottom independently of connector order.
handles = get_param(block, 'PortHandles');
ports = [handles.LConn(:); handles.RConn(:)];
bounds = get_param(block, 'Position');
sidesOrder = {'left', 'right', 'top', 'bottom'};
sides = zeros(size(ports));
for k = 1:numel(ports)
    pos = get_param(ports(k), 'Position');
    [~, sides(k)] = min(abs([pos(1)-bounds(1), pos(1)-bounds(3), ...
        pos(2)-bounds(2), pos(2)-bounds(4)]));
end
physicalPort = ports(sides == find(strcmp(side, sidesOrder), 1));
assert(isscalar(physicalPort), 'CellVeriq:PhysicalPort', ...
    'Expected one physical port on the %s side of %s.', side, getfullname(block));
end

function physicalPort = only_physical_port(block)
handles = get_param(block, 'PortHandles');
physicalPort = [handles.LConn(:); handles.RConn(:)];
assert(isscalar(physicalPort), 'CellVeriq:PhysicalPort', ...
    'Expected a single physical port on %s.', getfullname(block));
end

function wire(model, first, second)
add_line(model, first, second, 'autorouting', 'on');
end

function add_telemetry_outputs(model)
system = [model '/Pack telemetry'];
add_block('simulink/Ports & Subsystems/Subsystem', system, ...
    'Position', [1080 300 1230 545]);
Simulink.SubSystem.deleteContents(system);
add_block('simulink/Signal Routing/Mux', [system '/Four cell vectors'], ...
    'Inputs', '4', 'Position', [140 35 145 260]);
for k = 1:4
    y = 15 + 56*k;
    name = sprintf('Cell %d', k);
    add_block('simulink/Ports & Subsystems/In1', [system '/' name], ...
        'Port', num2str(k), 'Position', [35 y 65 y+14]);
    add_line(system, [name '/1'], sprintf('Four cell vectors/%d', k), 'autorouting', 'on');
    add_line(model, sprintf('Cell %d telemetry/1', k), sprintf('Pack telemetry/%d', k), ...
        'autorouting', 'on');
end
add_block('simulink/Ports & Subsystems/In1', [system '/Measured pack voltage'], ...
    'Port', '5', 'Position', [35 300 65 314]);
add_line(model, 'Measured pack voltage/1', 'Pack telemetry/5', 'autorouting', 'on');
add_log(system, 'Cell telemetry log', 'physical_cells', [200 310 325 345]);
add_line(system, 'Four cell vectors/1', 'Cell telemetry log/1', 'autorouting', 'on');

select(system, 'Cell voltages', '[1 6 11 16]', [220 35 320 65]);
select(system, 'Series current', '5', [220 130 320 160]);
select(system, 'Cell temperatures', '[2 7 12 17]', [220 185 320 215]);
select(system, 'Cell SOC values', '[3 8 13 18]', [220 245 320 275]);
add_block('simulink/Math Operations/MinMax', [system '/Hottest cell'], ...
    'Function', 'max', 'Inputs', '1', 'Position', [375 185 410 215]);
add_block('simulink/Math Operations/Sum', [system '/Sum cell SOC'], ...
    'Inputs', '+', 'Position', [375 245 410 275]);
add_block('simulink/Math Operations/Gain', [system '/Mean SOC'], ...
    'Gain', '1/4', 'Position', [455 245 495 275]);
add_line(system, 'Cell temperatures/1', 'Hottest cell/1', 'autorouting', 'on');
add_line(system, 'Cell SOC values/1', 'Sum cell SOC/1', 'autorouting', 'on');
add_line(system, 'Sum cell SOC/1', 'Mean SOC/1', 'autorouting', 'on');

add_block('simulink/Signal Routing/Mux', [system '/Pack values'], ...
    'Inputs', '4', 'Position', [535 330 540 405]);
add_log(system, 'Pack telemetry log', 'physical_pack', [590 345 720 380]);
add_line(system, 'Pack values/1', 'Pack telemetry log/1', 'autorouting', 'on');

sources = {'Cell voltages', 'Measured pack voltage', 'Series current', 'Hottest cell', 'Mean SOC'};
names = {'cell_voltage_v', 'pack_voltage_v', 'pack_current_a', 'pack_temp_c', 'soc_ref'};
for k = 1:numel(names)
    y = 45 + 54*(k - 1);
    port = num2str(k);
    add_block('simulink/Ports & Subsystems/Out1', [system '/' names{k}], ...
        'Port', port, 'Position', [645 y 675 y+14]);
    add_line(system, [sources{k} '/1'], [names{k} '/1'], 'autorouting', 'on');
    if k > 1
        add_line(system, [sources{k} '/1'], sprintf('Pack values/%d', k-1), 'autorouting', 'on');
    end
    outerY = 310 + 47*(k - 1);
    add_block('simulink/Ports & Subsystems/Out1', [model '/' names{k}], ...
        'Port', port, 'Position', [1320 outerY 1350 outerY+14]);
    add_line(model, ['Pack telemetry/' port], [names{k} '/1'], 'autorouting', 'on');
end
end

function select(system, name, indices, position)
add_block('simulink/Signal Routing/Selector', [system '/' name], ...
    'InputPortWidth', '20', 'Indices', indices, 'Position', position);
add_line(system, 'Four cell vectors/1', [name '/1'], 'autorouting', 'on');
end

function add_log(system, name, variable, position)
add_block('simulink/Sinks/To Workspace', [system '/' name], ...
    'VariableName', variable, 'SaveFormat', 'Timeseries', 'SampleTime', '0.05', ...
    'Position', position);
end
