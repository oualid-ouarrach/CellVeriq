function figures = plot_phase1_diagnostics(results, outputDir)
%PLOT_PHASE1_DIAGNOSTICS Plot the reference plant and injected measurements.
if ~isfolder(outputDir)
    mkdir(outputDir);
end
figures = gobjects(2, 1);
figures(1) = figure('Name', 'CellVeriq normal operation', 'Color', 'white', ...
    'Position', [50 100 1000 660]);
normalLayout = tiledlayout(figures(1), 2, 2, 'TileSpacing', 'compact');
title(normalLayout, '4S1P battery reference');
normalNames = ["normal_charge" "normal_discharge"];
for k = 1:numel(normalNames)
    result = results([results.name] == normalNames(k));
    plant = result.plant;
    voltageAx = nexttile(normalLayout, k);
    plot(voltageAx, plant.time_s, plant.cell_voltage_v, 'LineWidth', 1.2);
    title(voltageAx, strrep(result.name, '_', ' '));
    xlabel(voltageAx, 'Time (s)');
    ylabel(voltageAx, 'Cell voltage (V)');
    legend(voltageAx, {'Cell 1', 'Cell 2', 'Cell 3', 'Cell 4'}, ...
        'Location', 'best', 'NumColumns', 2);
    grid(voltageAx, 'on');

    socAx = nexttile(normalLayout, k + numel(normalNames));
    yyaxis(socAx, 'left');
    plot(socAx, plant.time_s, 100 * plant.soc_ref, 'LineWidth', 1.2);
    ylabel(socAx, 'Reference SOC (%)');
    yyaxis(socAx, 'right');
    stairs(socAx, plant.time_s, plant.current_a, 'LineWidth', 1.2);
    ylabel(socAx, 'Current (A)');
    xlabel(socAx, 'Time (s)');
    grid(socAx, 'on');
end
exportgraphics(normalLayout, fullfile(outputDir, 'battery_normal.png'), 'Resolution', 160);

figures(2) = figure('Name', 'CellVeriq fault scenarios', 'Color', 'white', ...
    'Position', [75 70 1160 780]);
faultLayout = tiledlayout(figures(2), 3, 3, 'TileSpacing', 'compact');
title(faultLayout, 'Fault stimuli and ground truth');
faultResults = results(~ismember([results.name], normalNames));
for k = 1:numel(faultResults)
    result = faultResults(k);
    fault_axes(nexttile(faultLayout), result);
end
exportgraphics(faultLayout, fullfile(outputDir, 'battery_faults.png'), 'Resolution', 160);
end

function fault_axes(ax, result)
data = result.samples;
limits = result.config.operatingLimits;
truth = [];
limit = [];
switch result.name
    case {"cell_undervoltage", "fault_recovery"}
        primary = data.true_cell_v1_v;
        limit = limits.cellMinV;
        units = 'Cell 1 voltage (V)';
    case "cell_overvoltage"
        primary = data.true_cell_v2_v;
        limit = limits.cellMaxV;
        units = 'Cell 2 voltage (V)';
    case "discharge_overcurrent"
        primary = data.true_current_a;
        limit = limits.maxDischargeA;
        units = 'Current (A)';
    case "charge_overcurrent"
        primary = data.true_current_a;
        limit = -limits.maxChargeA;
        units = 'Current (A)';
    case "overtemperature"
        primary = data.true_temp_c;
        limit = limits.maxTempC;
        units = 'Max cell temperature (°C)';
    case "invalid_measurement"
        primary = data.meas_current_a;
        truth = data.true_current_a;
        units = 'Current (A)';
    case {"sensor_offset", "sensor_stuck"}
        primary = data.meas_cell_v2_v;
        truth = data.true_cell_v2_v;
        units = 'Cell 2 voltage (V)';
end
time_s = data.time_s;
active = data.fault_label ~= "none";
plot(ax, time_s, primary, 'LineWidth', 1.2);
hold(ax, 'on');
if ~isempty(truth)
    plot(ax, time_s, truth, '--', 'LineWidth', 1.2);
    markers = truth;
else
    yline(ax, limit, '--', 'Limit');
    markers = primary;
end
scatter(ax, time_s(active), markers(active), 15, [0.72 0.12 0.12], 'filled');
if ~isempty(truth)
    legend(ax, {'Measured', 'True', 'Active label'}, 'Location', 'best');
end
hold(ax, 'off');
title(ax, strrep(result.name, '_', ' '));
ylabel(ax, units);
xlabel(ax, 'Time (s)');
grid(ax, 'on');
end
