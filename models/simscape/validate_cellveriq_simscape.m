function errors = validate_cellveriq_simscape(modelPath, config)
%VALIDATE_CELLVERIQ_SIMSCAPE Compare the physical circuit to the nominal ECM.
[outputDir, modelName] = fileparts(modelPath);
load_system(fullfile(outputDir, 'cellveriq_physical_lib.slx'));
wasLoaded = bdIsLoaded(modelName);
load_system(modelPath);
if ~wasLoaded
    closeModel = onCleanup(@() close_system(modelName, 0)); %#ok<NASGU>
end
workspace = get_param(modelName, 'ModelWorkspace');
assert(isequal(getVariable(workspace, 'cellConfig'), config), ...
    'CellVeriq:PhysicalConfiguration', 'The model must be rebuilt with the validation config.');
profile = getVariable(workspace, 'currentProfile');
sampleRate = 20;
time_s = (0:round(sampleRate * profile(end, 1)))' / sampleRate;
current_a = interp1(profile(:, 1), profile(:, 2), time_s, 'previous');
reference = simulate_battery(config, time_s, current_a);

result = sim(modelName);
cells = samples(result.get('physical_cells'), time_s, 20);
pack = samples(result.get('physical_pack'), time_s, 4);

% An event-time sample can be taken on either side of a current discontinuity.
% Keep all state samples and check feedthrough signals between events.
steady = true(size(time_s));
for transition = profile(find(diff(profile(:, 2)) ~= 0) + 1, 1).'
    steady = steady & abs(time_s - transition) > 1e-8;
end

errors.cell_voltage_v = difference(cells(steady, 1:5:16), reference.cell_voltage_v(steady, :));
errors.cell_temp_c = difference(cells(:, 2:5:17), reference.cell_temp_c);
errors.cell_soc = difference(cells(:, 3:5:18), reference.cell_soc);
errors.cell_polarization_v = difference(cells(:, 4:5:19), reference.cell_polarization_v);
errors.cell_current_a = difference(cells(steady, 5:5:20), repmat(current_a(steady), 1, 4));
errors.pack_voltage_v = difference(pack(steady, 1), reference.pack_voltage_v(steady));
errors.pack_kvl_v = difference(pack(:, 1), sum(cells(:, 1:5:16), 2));
errors.pack_current_a = difference(pack(steady, 2), reference.current_a(steady));
errors.pack_temp_c = difference(pack(:, 3), reference.pack_temp_c);
errors.soc_ref = difference(pack(:, 4), reference.soc_ref);

assert(errors.cell_voltage_v <= 5e-4 && errors.pack_voltage_v <= 2e-3, ...
    'CellVeriq:PhysicalVoltage', 'Cell and pack voltage errors are %.4g V and %.4g V.', ...
    errors.cell_voltage_v, errors.pack_voltage_v);
assert(errors.pack_kvl_v <= 1e-6, 'CellVeriq:PhysicalKvl', ...
    'The measured pack voltage differs from the cell voltage sum by %.4g V.', errors.pack_kvl_v);
assert(errors.cell_current_a <= 1e-6 && errors.pack_current_a <= 1e-6, ...
    'CellVeriq:PhysicalCurrent', 'Cell and pack current errors are %.4g A and %.4g A.', ...
    errors.cell_current_a, errors.pack_current_a);
assert(errors.cell_soc <= 2e-5 && errors.soc_ref <= 2e-5, ...
    'CellVeriq:PhysicalSoc', 'Cell and reference SOC errors are %.4g and %.4g.', ...
    errors.cell_soc, errors.soc_ref);
assert(errors.cell_polarization_v <= 2e-4, 'CellVeriq:PhysicalPolarization', ...
    'Cell polarization voltage error is %.4g V.', errors.cell_polarization_v);
assert(errors.cell_temp_c <= 2e-3 && errors.pack_temp_c <= 2e-3, ...
    'CellVeriq:PhysicalTemperature', 'Cell and pack temperature errors are %.4g and %.4g degrees C.', ...
    errors.cell_temp_c, errors.pack_temp_c);
end

function data = samples(signal, expectedTime, width)
t = signal.Time(:);
assert(isequal(size(t), size(expectedTime)) && all(abs(t - expectedTime) <= 1e-8), ...
    'CellVeriq:PhysicalTime', 'Simscape telemetry did not cover the validation sample grid.');
data = signal.Data;
if ~signal.IsTimeFirst
    lastDimension = ndims(data);
    data = permute(data, [lastDimension 1:lastDimension-1]);
end
data = reshape(data, numel(t), []);
assert(size(data, 2) == width && all(isfinite(data), 'all'), ...
    'CellVeriq:PhysicalTelemetry', 'Unexpected or nonfinite Simscape telemetry.');
end

function errorValue = difference(actual, reference)
errorValue = max(abs(actual - reference), [], 'all');
end
