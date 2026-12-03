function received = demo_can_matlab()
%DEMO_CAN_MATLAB Pack, send, and verify four DBC messages on virtual CAN.
folder = fileparts(mfilename('fullpath'));
db = canDatabase(fullfile(folder, 'CellVeriq.dbc'));
tx = canChannel('MathWorks', 'Virtual 1', 1);
rx = canChannel('MathWorks', 'Virtual 1', 2);
rx.Database = db;
cleanup = onCleanup(@() stopChannels(tx, rx)); %#ok<NASGU>

cells = canMessage(db, 'CellVoltages');
cells.Signals.Cell1Voltage = 2.750;
cells.Signals.Cell2Voltage = 3.840;
cells.Signals.Cell3Voltage = 3.890;
cells.Signals.Cell4Voltage = 3.930;

pack = canMessage(db, 'PackMeasurements');
pack.Signals.PackVoltage = 14.410;
pack.Signals.PackTemperature = 55.4;
pack.Signals.PackCurrent = -2.50;
pack.Signals.MeasurementsValid = 1;

soc = canMessage(db, 'SocState');
soc.Signals.Soc = 53.21;
soc.Signals.OperatingState = 2;

faults = canMessage(db, 'FaultStatus');
faults.Signals.ActiveCellUV = 1;
faults.Signals.PendingOvertemperature = 1;

outgoing = {cells, pack, soc, faults};
expectedIds = repmat([hex2dec('320'), hex2dec('321'), ...
    hex2dec('322'), hex2dec('323')], 1, 5);
expectedData = cell(size(expectedIds));
packIndices = 2:4:numel(expectedIds);
start(rx);
start(tx);

% Publish five snapshots at a nominal 100 ms cadence.
period = 0.1;
firstCounter = 42;
schedule = tic;
index = 0;
for sample = 1:numel(packIndices)
    pause(max(0, (sample - 1) * period - toc(schedule)));
    pack.Signals.SampleCounter = firstCounter + sample - 1;
    outgoing{2} = pack;
    for k = 1:numel(outgoing)
        message = outgoing{k};
        index = index + 1;
        expectedData{index} = double(message.Data);
        transmit(tx, message);
    end
end

deadline = tic;
while rx.MessagesAvailable < numel(expectedIds) && toc(deadline) < 2
    pause(0.01);
end
received = receive(rx, Inf);
assert(numel(received) == numel(expectedIds), ...
    'CellVeriq:CANFrameCount', 'Expected %d frames and received %d.', ...
    numel(expectedIds), numel(received));
for k = 1:numel(received)
    frame = received(k);
    assert(frame.ID == expectedIds(k) && ~frame.Extended && ~frame.Remote && ~frame.Error && ...
        isequal(double(frame.Data(:)), expectedData{k}(:)), ...
        'CellVeriq:CANPayloadMismatch', 'Virtual CAN frame %d differs.', k);
end
for sample = 1:numel(packIndices)
    frame = received(packIndices(sample));
    assert(abs(frame.Signals.PackCurrent + 2.5) < 1e-10 && ...
        frame.Signals.SampleCounter == firstCounter + sample - 1, ...
        'CellVeriq:CANDecodeMismatch', 'Pack sample %d did not decode as expected.', sample);
end
fprintf('Virtual CAN verified %d frames across %d snapshots.\n', ...
    numel(received), numel(packIndices));
lastPack = received(packIndices(end));
disp(lastPack.Signals);
end

function stopChannels(tx, rx)
if tx.Running
    stop(tx);
end
if rx.Running
    stop(rx);
end
end
