function result = build_and_verify_simulink(outputDir, battery, profile, plant)
%BUILD_AND_VERIFY_SIMULINK Execute the generated plant and check numerical parity.
modelPath = build_cellveriq_simulink(outputDir, battery, profile);
[~, model] = fileparts(modelPath);
load_system(modelPath);
cleanup = onCleanup(@() close_system(model, 0)); %#ok<NASGU>
simulation = sim(model);

signalNames = {'current_a', 'cell_soc', 'soc_ref', 'cell_voltage_v', ...
    'cell_polarization_v', 'pack_voltage_v', 'cell_temp_c', 'pack_temp_c'};
absoluteTolerance = 1e-9;
timeTolerance = 16 * eps(max(1, plant.time_s(end)));
maximumError = struct();
for k = 1:numel(signalNames)
    name = signalNames{k};
    logged = simulation.get(name);
    loggedTime = logged.Time(:);
    if ~isequal(size(loggedTime), size(plant.time_s)) || any(~isfinite(loggedTime)) || ...
            any(abs(loggedTime - plant.time_s) > timeTolerance)
        error('CellVeriq:SimulinkTime', 'Unexpected sample times for %s.', name);
    end

    values = logged.Data;
    if ~logged.IsTimeFirst
        order = [ndims(values), 1:ndims(values)-1];
        values = permute(values, order);
    end
    values = reshape(values, numel(loggedTime), []);
    expected = plant.(name);
    if ~isequal(size(values), size(expected)) || any(~isfinite(values(:)))
        error('CellVeriq:SimulinkShape', 'Unexpected dimensions or nonfinite values for %s.', name);
    end
    maximumError.(name) = max(abs(values(:) - expected(:)));
    if maximumError.(name) > absoluteTolerance
        error('CellVeriq:SimulinkParity', ...
            '%s maximum error %.6g exceeds the absolute tolerance %.6g.', ...
            name, maximumError.(name), absoluteTolerance);
    end
end

result = struct('modelPath', modelPath, 'sampleCount', numel(plant.time_s), ...
    'absoluteTolerance', absoluteTolerance, 'maximumError', maximumError);
end
