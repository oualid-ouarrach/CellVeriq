function modelPath = build_stateflow_reference(outputDir)
%BUILD_STATEFLOW_REFERENCE Generate and exercise the three-mode status projection.
model = 'CellVeriqModeReference';
if bdIsLoaded(model)
    error('CellVeriq:ModelLoaded', 'Close the loaded model %s before rebuilding.', model);
end
if ~isfolder(outputDir)
    mkdir(outputDir);
end
modelPath = fullfile(outputDir, [model '.slx']);

sfnew('-MATLAB', model);
cleanup = onCleanup(@() close_system(model, 0)); %#ok<NASGU>
machine = find(sfroot, '-isa', 'Stateflow.Machine', 'Name', model);
chart = machine.find('-isa', 'Stateflow.Chart');
chart.Name = 'Operating mode';
chart.ChartUpdate = 'DISCRETE';
chart.SampleTime = '1';
set_param(chart.Path, 'Position', [246 79 392 165]);

chart_data(chart, 'active', 'Input', 'uint32', 1);
chart_data(chart, 'pending', 'Input', 'uint32', 2);
chart_data(chart, 'mode', 'Output', 'uint8', 1);
normal = state(chart, 'NORMAL', 0, [93 208 122 69]);
warningState = state(chart, 'WARNING', 1, [542 208 122 69]);
fault = state(chart, 'FAULT', 2, [310 434 122 69]);

% Initial routing uses the same mutually exclusive predicates as mode updates.
isNormal = '[active == 0 && pending == 0]';
isWarning = '[active == 0 && pending ~= 0]';
isFault = '[active ~= 0]';
junction = Stateflow.Junction(chart);
junction.Position.Center = [367 74];

initial = Stateflow.Transition(chart);
initial.Destination = junction;
initial.DestinationOClock = 0;
initial.SourceEndpoint = [367 24];
initial.MidPoint = [367 45];

transition(chart, junction, normal, isNormal, [9 0], [187 128], [78 94 210 18]);
transition(chart, junction, warningState, isWarning, [3 0], [557 128], [468 94 216 18]);
transition(chart, junction, fault, '', [6 0], [367 330], [374 137 100 18]);
transition(chart, normal, warningState, isWarning, [2 10], [366 189], [239 167 230 18]);
transition(chart, warningState, normal, isNormal, [8 4], [366 275], [237 282 230 18]);
transition(chart, normal, fault, isFault, [5 10], [230 369], [114 344 110 18]);
transition(chart, fault, normal, isNormal, [9 6], [219 418], [25 390 225 18]);
transition(chart, warningState, fault, isFault, [7 2], [507 365], [513 338 120 18]);
transition(chart, fault, warningState, isWarning, [3 6], [531 417], [525 400 225 18]);

time = (0:7)';
activeMask = uint32([1; 0; 0; 0; 4; 0; 16; 16]);
pendingMask = uint32([2; 2; 0; 1; 0; 0; 0; 2]);
expected = uint8([2; 1; 0; 1; 2; 0; 2; 2]);

workspace = get_param(model, 'ModelWorkspace');
assignin(workspace, 'activeMask', timeseries(activeMask, time));
assignin(workspace, 'pendingMask', timeseries(pendingMask, time));
set_param(model, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
    'FixedStep', '1', 'StopTime', num2str(time(end)), ...
    'ReturnWorkspaceOutputs', 'on', 'SaveTime', 'off', 'SaveOutput', 'off');

add_mask_input(model, 'Active fault mask', 'activeMask', [37 55 162 89]);
add_mask_input(model, 'Pending fault mask', 'pendingMask', [37 137 162 171]);
add_block('simulink/Sinks/To Workspace', [model '/Observed mode'], ...
    'Position', [480 105 609 137], 'VariableName', 'operating_mode', ...
    'SaveFormat', 'Timeseries', 'MaxDataPoints', 'inf');
add_line(model, 'Active fault mask/1', 'Operating mode/1', 'autorouting', 'on');
add_line(model, 'Pending fault mask/1', 'Operating mode/2', 'autorouting', 'on');
add_line(model, 'Operating mode/1', 'Observed mode/1', 'autorouting', 'on');

note = Simulink.Annotation(model, 'Mode reference | Fault masks supplied by the C firmware interface');
note.Position = [37 19 620 36];
save_system(model, modelPath);
simulation = sim(model);
observed = simulation.get('operating_mode');
if ~isequal(observed.Time(:), time) || ~isequal(observed.Data(:), expected)
    error('CellVeriq:StateflowMode', 'The Stateflow mode sequence did not match the reference.');
end
end

function chart_data(chart, name, scope, type, port)
data = Stateflow.Data(chart);
data.Name = name;
data.Scope = scope;
data.DataType = type;
data.Props.Array.Size = '1';
data.Port = port;
end

function object = state(chart, name, value, position)
object = Stateflow.State(chart);
object.Position = position;
object.LabelString = sprintf('%s\nentry: mode = uint8(%d);', name, value);
end

function transition(chart, source, destination, label, ports, midpoint, labelPosition)
object = Stateflow.Transition(chart);
object.Source = source;
object.Destination = destination;
object.SourceOClock = ports(1);
object.DestinationOClock = ports(2);
object.LabelString = label;
object.MidPoint = midpoint;
object.LabelPosition = labelPosition;
end

function add_mask_input(model, name, variable, position)
add_block('simulink/Sources/From Workspace', [model '/' name], ...
    'Position', position, 'VariableName', variable, 'SampleTime', '1', ...
    'Interpolate', 'off', 'OutputAfterFinalValue', 'Holding final value');
end
