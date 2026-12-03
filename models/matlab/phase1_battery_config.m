function config = phase1_battery_config()
%PHASE1_BATTERY_CONFIG Illustrative 4S1P cell parameters in SI units.
config.cellCount = 4;
config.capacityAh = [3.00 3.00 3.00 3.00];
config.initialSoc = [0.65 0.65 0.65 0.65];
config.ocvSoc = [0 0.02 0.05 0.10 0.20 0.35 0.50 0.65 0.80 0.90 0.95 1];
config.ocvV = [2.90 3.04 3.20 3.38 3.53 3.63 3.69 3.76 3.90 4.02 4.10 4.18];
config.r0Ohm = [0.040 0.041 0.039 0.040];
config.r1Ohm = [0.015 0.015 0.015 0.015];
config.c1F = [1500 1500 1500 1500];
config.thermalCapacityJPerK = [65 65 65 65];
config.thermalResistanceKPerW = [7 7 7 7];
config.ambientTempC = [25 25 25 25];
config.initialTempC = [25 25 25 25];
config.operatingLimits = struct('cellMinV', 2.80, 'cellMaxV', 4.20, ...
    'maxDischargeA', 8.00, 'maxChargeA', 4.00, 'maxTempC', 55.00);
end
