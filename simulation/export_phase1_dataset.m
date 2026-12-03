function csvPath = export_phase1_dataset(samples, outputDir)
%EXPORT_PHASE1_DATASET Save firmware replay data and physical ground truth.
if ~isfolder(outputDir)
    mkdir(outputDir);
end
csvPath = fullfile(outputDir, 'phase1_samples.csv');
[file, detail] = fopen(csvPath, 'wt', 'n', 'UTF-8');
if file == -1
    error('CellVeriq:DatasetOpen', 'Could not open %s. %s', csvPath, detail);
end
fileCleanup = onCleanup(@() fclose(file)); %#ok<NASGU>
fprintf(file, '%s\n', strjoin(samples.Properties.VariableNames, ','));
format = ['%s' repmat(',%.17g', 1, 9) ',%d,%s,%s,%d' ...
    repmat(',%.17g', 1, 16) '\n'];
for row = 1:height(samples)
    % fprintf preserves NaN as an explicit token for the C replay reader.
    values = table2cell(samples(row, :));
    fprintf(file, format, values{:});
end
[detail, status] = ferror(file);
if status ~= 0
    error('CellVeriq:DatasetWrite', 'Could not write %s. %s', csvPath, detail);
end
end
