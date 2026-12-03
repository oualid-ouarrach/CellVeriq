function report = run_phase1(outputDir)
%RUN_PHASE1 Build and exercise the Phase 1 models available on this host.
% From the repository root in MATLAB R2024b: report = run_phase1;

repo = fileparts(mfilename('fullpath'));
if nargin == 0 || isempty(outputDir)
    outputDir = fullfile(repo, 'artifacts', 'phase1');
end
outputDir = char(outputDir);
previousPath = path;
pathCleanup = onCleanup(@() path(previousPath)); %#ok<NASGU>
addpath(fullfile(repo, 'models', 'matlab'), ...
    fullfile(repo, 'models', 'simulink'), ...
    fullfile(repo, 'models', 'simscape'), fullfile(repo, 'simulation'), ...
    fullfile(repo, 'tests'), fullfile(repo, 'communication', 'can'));

[created, message] = mkdir(outputDir);
if ~created
    error('CellVeriq:OutputFolder', '%s', message);
end
[exists, attributes] = fileattrib(outputDir);
if ~exists
    error('CellVeriq:OutputFolder', 'Could not resolve directory %s.', outputDir);
end
outputDir = attributes.Name;

report.release = version('-release');
report.output_dir = outputDir;
report.steps = struct('name', {}, 'status', {}, 'detail', {});
fprintf('CellVeriq Phase 1, MATLAB %s\nOutput folder %s\n', report.release, outputDir);
if ~strcmp(report.release, '2024b')
    fprintf('The target release for local validation is R2024b.\n');
end
canSimulink = capability('Simulink', 'Simulink', 'new_system');
canStateflow = capability('Stateflow', 'Stateflow', 'sfroot');
canSimscape = capability('Simscape', 'Simscape', 'sscbuild');
canVnt = capability('Vehicle Network Toolbox', 'Vehicle_Network_Toolbox', 'canChannel');
report.capabilities = struct('simulink', canSimulink, 'stateflow', canStateflow, ...
    'simscape', canSimscape, 'vehicle_network_toolbox', canVnt);

ranNumerical = false;
try
    [samples, results] = run_battery_scenarios();
    if isempty(samples) || isempty(results)
        error('CellVeriq:EmptyScenarios', 'The numerical simulation returned no samples.');
    end
    ranNumerical = true;
    record('Numerical scenarios', 'PASS', ...
        sprintf('%d scenarios, %d samples', numel(results), height(samples)));
catch exception
    failed('Numerical scenarios', exception);
end

if ranNumerical
    attempt('Numerical acceptance checks', @verify_battery_matlab);
    attempt('CSV export', @() export_phase1_dataset(samples, outputDir));
    attempt('Diagnostic plots', @() plot_phase1_diagnostics(results, outputDir));
else
    record('Numerical acceptance checks', 'SKIP', 'Numerical scenarios are unavailable.');
    record('CSV export', 'SKIP', 'Numerical scenarios are unavailable.');
    record('Diagnostic plots', 'SKIP', 'Numerical scenarios are unavailable.');
end

if canSimulink && ranNumerical
    attempt('Simulink model and numerical comparison', @checkSimulink);
else
    record('Simulink model and numerical comparison', 'SKIP', ...
        'Requires Simulink and successful numerical scenarios.');
end
if canSimulink && canStateflow
    attempt('Stateflow reference generation', @() build_stateflow_reference(outputDir));
else
    record('Stateflow reference generation', 'SKIP', 'Requires Simulink and Stateflow.');
end
if canSimulink && canSimscape && ranNumerical
    attempt('Simscape model and numerical comparison', @checkSimscape);
else
    record('Simscape model and numerical comparison', 'SKIP', ...
        'Requires Simulink, Simscape with sscbuild, and successful numerical scenarios.');
end

report.failed = any(strcmp({report.steps.status}, 'FAIL'));
report.skipped = any(strcmp({report.steps.status}, 'SKIP'));
report.status_file = fullfile(outputDir, 'phase1_status.txt');
writeStatus(report);
fprintf('Status report %s\n', report.status_file);

    function record(name, status, detail)
        report.steps(end + 1) = struct('name', name, 'status', status, 'detail', detail);
        fprintf('[%s] %s', status, name);
        if ~isempty(detail)
            fprintf(' | %s', detail);
        end
        fprintf('\n');
    end

    function failed(name, exception)
        record(name, 'FAIL', getReport(exception, 'extended', 'hyperlinks', 'off'));
    end

    function attempt(name, operation)
        try
            operation();
            record(name, 'PASS', '');
        catch exception
            failed(name, exception);
        end
    end

    function checkSimulink
        nominal = results([results.name] == "normal_discharge");
        simResult = build_and_verify_simulink( ...
            outputDir, nominal.config, nominal.profile, nominal.plant);
        report.simulink_result = simResult;
    end

    function checkSimscape
        nominal = results([results.name] == "normal_discharge");
        modelPath = build_cellveriq_simscape(outputDir, nominal.config);
        report.simscape_errors = validate_cellveriq_simscape(modelPath, nominal.config);
    end
end

function available = capability(product, feature, entryPoint)
% A positive license probe permits an attempt; the operation can still fail.
available = ~isempty(which(entryPoint)) && license('test', feature);
if available
    detail = 'available for validation attempt';
else
    detail = 'required API or license unavailable';
end
fprintf('%s | %s\n', product, detail);
end

function writeStatus(report)
[file, message] = fopen(report.status_file, 'w', 'n', 'UTF-8');
if file < 0
    error('CellVeriq:StatusFile', '%s', message);
end
fileCleanup = onCleanup(@() fclose(file)); %#ok<NASGU>
fprintf(file, 'MATLAB release %s\nOutput folder %s\n', report.release, report.output_dir);
names = fieldnames(report.capabilities);
for index = 1:numel(names)
    feature = names{index};
    fprintf(file, 'Capability %s = %d\n', feature, report.capabilities.(feature));
end
for index = 1:numel(report.steps)
    step = report.steps(index);
    fprintf(file, '[%s] %s\n', step.status, step.name);
    if ~isempty(step.detail)
        fprintf(file, '%s\n', step.detail);
    end
end
end
