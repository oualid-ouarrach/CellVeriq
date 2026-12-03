function plant = simulate_battery(config, time_s, current_a)
%SIMULATE_BATTERY Calculate a 4S1P first-order ECM at requested sample times.
% Positive current discharges all four series cells. Sample k current is
% held through the next interval and applied to the present terminal voltage.
validateattributes(config, {'struct'}, {'scalar'}, mfilename, 'config');
validateattributes(config.cellCount, {'numeric'}, {'real', 'finite', 'scalar'}, ...
    mfilename, 'config.cellCount');
if config.cellCount ~= 4
    error('CellVeriq:BatteryTopology', 'The reference plant requires four series cells.');
end
validateattributes(time_s, {'numeric'}, {'real', 'finite', 'vector', 'nonempty'}, ...
    mfilename, 'time_s');
validateattributes(current_a, {'numeric'}, {'real', 'finite', 'vector', ...
    'numel', numel(time_s)}, mfilename, 'current_a');
time_s = double(time_s(:));
current_a = double(current_a(:));
if time_s(1) ~= 0 || any(diff(time_s) <= 0)
    error('CellVeriq:BatteryTime', 'Time must start at zero and increase strictly.');
end

positiveFields = {'capacityAh', 'r0Ohm', 'r1Ohm', 'c1F', ...
    'thermalCapacityJPerK', 'thermalResistanceKPerW'};
for k = 1:numel(positiveFields)
    field = positiveFields{k};
    validateattributes(config.(field), {'double'}, {'real', 'finite', ...
        'size', [1 config.cellCount], 'positive'}, mfilename, ['config.' field]);
end
validateattributes(config.initialSoc, {'double'}, {'real', 'finite', ...
    'size', [1 config.cellCount], '>=', 0, '<=', 1}, mfilename, 'config.initialSoc');
validateattributes(config.ambientTempC, {'double'}, {'real', 'finite', ...
    'size', [1 config.cellCount], '>', -273.15}, mfilename, 'config.ambientTempC');
validateattributes(config.initialTempC, {'double'}, {'real', 'finite', ...
    'size', [1 config.cellCount], '>', -273.15}, mfilename, 'config.initialTempC');
validateattributes(config.ocvSoc, {'double'}, {'real', 'finite', 'row', ...
    'nonempty'}, mfilename, 'config.ocvSoc');
validateattributes(config.ocvV, {'double'}, {'real', 'finite', 'row', ...
    'positive', 'size', size(config.ocvSoc)}, mfilename, 'config.ocvV');
if config.ocvSoc(1) ~= 0 || config.ocvSoc(end) ~= 1 || ...
        any(diff(config.ocvSoc) <= 0) || any(diff(config.ocvV) < 0)
    error('CellVeriq:BatteryOcv', ...
        'OCV breakpoints must increase from SOC 0 to 1 with nondecreasing voltage.');
end

sampleCount = numel(time_s);
cellSoc = zeros(sampleCount, config.cellCount);
cellV = zeros(sampleCount, config.cellCount);
cellTempC = zeros(sampleCount, config.cellCount);
polarizationV = zeros(sampleCount, config.cellCount);
cellSoc(1, :) = config.initialSoc;
cellTempC(1, :) = config.initialTempC;
electricalTauS = config.r1Ohm .* config.c1F;
thermalTauS = config.thermalResistanceKPerW .* config.thermalCapacityJPerK;
for k = 1:sampleCount
    current = current_a(k);
    ocv = interp1(config.ocvSoc, config.ocvV, cellSoc(k, :), 'linear');
    cellV(k, :) = ocv - current .* config.r0Ohm - polarizationV(k, :);
    if k < sampleCount
        dt = time_s(k + 1) - time_s(k);
        cellSoc(k + 1, :) = min(1, max(0, ...
            cellSoc(k, :) - current * dt ./ (3600 .* config.capacityAh)));
        electricalWeight = -expm1(-dt ./ electricalTauS);
        polarizationV(k + 1, :) = polarizationV(k, :) + electricalWeight .* ...
            (current .* config.r1Ohm - polarizationV(k, :));
        heatW = current^2 .* config.r0Ohm + polarizationV(k, :).^2 ./ config.r1Ohm;
        thermalEquilibriumC = config.ambientTempC + config.thermalResistanceKPerW .* heatW;
        thermalWeight = -expm1(-dt ./ thermalTauS);
        cellTempC(k + 1, :) = cellTempC(k, :) + thermalWeight .* ...
            (thermalEquilibriumC - cellTempC(k, :));
    end
end
plant.time_s = time_s;
plant.current_a = current_a;
plant.cell_voltage_v = cellV;
plant.cell_soc = cellSoc;
plant.cell_temp_c = cellTempC;
plant.cell_polarization_v = polarizationV;
plant.pack_voltage_v = sum(cellV, 2);
plant.pack_temp_c = max(cellTempC, [], 2);
plant.soc_ref = mean(cellSoc, 2);
end
