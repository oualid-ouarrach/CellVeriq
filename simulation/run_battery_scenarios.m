function [samples, results] = run_battery_scenarios()
%RUN_BATTERY_SCENARIOS Generate reproducible plant and sensor trajectories.
names = ["normal_charge", "normal_discharge", "cell_undervoltage", ...
    "cell_overvoltage", "discharge_overcurrent", "charge_overcurrent", ...
    "overtemperature", "invalid_measurement", "sensor_offset", ...
    "sensor_stuck", "fault_recovery"];
tables = cell(numel(names), 1);
results = struct('name', cell(numel(names), 1), 'config', [], ...
    'profile', [], 'plant', [], 'samples', []);
for k = 1:numel(names)
    config = phase1_battery_config();
    [config, time_s, current_a] = case_profile(names(k), config);
    plant = simulate_battery(config, time_s, current_a);
    tables{k} = case_samples(names(k), plant, config.operatingLimits);
    results(k).name = names(k);
    results(k).config = config;
    results(k).profile = struct('time_s', time_s, 'current_a', current_a);
    results(k).plant = plant;
    results(k).samples = tables{k};
end
samples = vertcat(tables{:});
end

function [config, time_s, current_a] = case_profile(name, config)
time_s = (0:39).';
if ismember(name, ["normal_charge", "normal_discharge"])
    time_s = (0:79).';
end
current_a = zeros(size(time_s));
faultWindow = time_s >= 8 & time_s < 20;
switch name
    case "normal_charge"
        current_a(time_s >= 5 & time_s < 25) = -1.25;
        current_a(time_s >= 25 & time_s < 50) = -2.75;
        current_a(time_s >= 50 & time_s < 65) = -1.75;
    case "normal_discharge"
        current_a(time_s >= 5 & time_s < 25) = 2.75;
        current_a(time_s >= 25 & time_s < 50) = 4.50;
        current_a(time_s >= 50 & time_s < 65) = 1.50;
    case {"cell_undervoltage", "fault_recovery"}
        config.initialSoc(1) = 0.034;
        config.r0Ohm(1) = 0.060;
        if name == "cell_undervoltage"
            current_a(time_s >= 8) = 6.20;
        else
            current_a(faultWindow) = 6.20;
        end
    case "cell_overvoltage"
        config.initialSoc(2) = 0.966;
        current_a(faultWindow) = -2.30;
    case "discharge_overcurrent"
        current_a(faultWindow) = 9.20;
    case "charge_overcurrent"
        current_a(faultWindow) = -5.20;
    case "overtemperature"
        config.initialTempC(3) = 58.50;
        current_a(:) = 1.00;
    case "invalid_measurement"
        current_a(:) = 1.20;
    case "sensor_offset"
        current_a(:) = 1.80;
    case "sensor_stuck"
        current_a(:) = 1.00;
        current_a(faultWindow) = 4.30;
end
end

function samples = case_samples(name, plant, limits)
time_s = plant.time_s;
measCurrent = plant.current_a;
measCellV = plant.cell_voltage_v;
measPackV = plant.pack_voltage_v;
measTemp = plant.pack_temp_c;
measSensorsValid = ones(size(time_s));
label = repmat("none", size(time_s));
source = repmat("none", size(time_s));
affectedCell = zeros(size(time_s));
faultWindow = time_s >= 8 & time_s < 20;
switch name
    case {"cell_undervoltage", "fault_recovery"}
        active = plant.cell_voltage_v(:, 1) <= limits.cellMinV;
        label(active) = "cell_undervoltage";
        source(active) = "physical";
        affectedCell(active) = 1;
    case "cell_overvoltage"
        active = plant.cell_voltage_v(:, 2) >= limits.cellMaxV;
        label(active) = name;
        source(active) = "physical";
        affectedCell(active) = 2;
    case "discharge_overcurrent"
        active = plant.current_a >= limits.maxDischargeA;
        label(active) = name;
        source(active) = "physical";
    case "charge_overcurrent"
        active = plant.current_a <= -limits.maxChargeA;
        label(active) = name;
        source(active) = "physical";
    case "overtemperature"
        active = plant.pack_temp_c >= limits.maxTempC;
        label(active) = name;
        source(active) = "physical";
        affectedCell(active) = 3;
    case "invalid_measurement"
        measCurrent(faultWindow) = NaN;
        measSensorsValid(faultWindow) = 0;
        label(faultWindow) = name;
        source(faultWindow) = "sensor";
    case "sensor_offset"
        measCellV(faultWindow, 2) = measCellV(faultWindow, 2) + 0.30;
        label(faultWindow) = name;
        source(faultWindow) = "sensor";
        affectedCell(faultWindow) = 2;
    case "sensor_stuck"
        lastGood = find(faultWindow, 1) - 1;
        measCellV(faultWindow, 2) = measCellV(lastGood, 2);
        label(faultWindow) = name;
        source(faultWindow) = "sensor";
        affectedCell(faultWindow) = 2;
end

samples = table(repmat(name, size(time_s)), time_s, ...
    repmat(plant.soc_ref(1), size(time_s)), measCurrent, ...
    measCellV(:, 1), measCellV(:, 2), measCellV(:, 3), measCellV(:, 4), ...
    measPackV, measTemp, measSensorsValid, label, source, affectedCell, ...
    'VariableNames', {'scenario_id', 'time_s', 'initial_soc_ref', ...
    'meas_current_a', 'meas_cell_v1_v', 'meas_cell_v2_v', 'meas_cell_v3_v', ...
    'meas_cell_v4_v', 'meas_pack_v', 'meas_temp_c', 'meas_sensors_valid', ...
    'fault_label', 'fault_source', 'affected_cell'});
trueMeasurements = array2table([plant.current_a, plant.cell_voltage_v, ...
    plant.pack_voltage_v, plant.pack_temp_c, plant.soc_ref, plant.cell_soc, ...
    plant.cell_temp_c], 'VariableNames', ...
    {'true_current_a', 'true_cell_v1_v', 'true_cell_v2_v', 'true_cell_v3_v', ...
    'true_cell_v4_v', 'true_pack_v', 'true_temp_c', 'true_soc_ref', ...
    'true_cell_soc1', 'true_cell_soc2', 'true_cell_soc3', 'true_cell_soc4', ...
    'true_cell_temp1_c', 'true_cell_temp2_c', 'true_cell_temp3_c', 'true_cell_temp4_c'});
samples = [samples trueMeasurements];
end
