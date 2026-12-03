#include "bms.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(condition) do {                                                   \
    if (!(condition)) {                                                         \
        fprintf(stderr, "%s:%d: %s failed\n", __func__, __LINE__, #condition);   \
        exit(EXIT_FAILURE);                                                     \
    }                                                                           \
} while (0)

static void sync_pack_voltage(BmsMeasurements *measurements)
{
    measurements->pack_voltage_v = 0.0;
    for (unsigned cell = 0; cell < BMS_CELL_COUNT; ++cell) {
        measurements->pack_voltage_v += measurements->cell_voltage_v[cell];
    }
}

static BmsMeasurements normal_measurements(void)
{
    BmsMeasurements measurements = {
        .cell_voltage_v = {3.65, 3.65, 3.65, 3.65},
        .current_a = 0.0,
        .temperature_c = 25.0,
        .sensors_valid = true
    };
    sync_pack_voltage(&measurements);
    return measurements;
}

static void check_step(BmsContext *context, const BmsMeasurements *measurements,
                       double dt_s, uint16_t active, uint16_t pending,
                       BmsState state, bool charge, bool discharge)
{
    BmsOutput output;
    CHECK(bms_step(context, measurements, dt_s, &output));
    if (output.active_faults != active || output.pending_faults != pending) {
        fprintf(stderr, "Faults for current %.3f A, pack %.3f V, temperature %.3f C:\n",
                measurements->current_a, measurements->pack_voltage_v,
                measurements->temperature_c);
        fprintf(stderr, "Active 0x%02x (expected 0x%02x), pending 0x%02x (expected 0x%02x)\n",
                (unsigned)output.active_faults, (unsigned)active,
                (unsigned)output.pending_faults, (unsigned)pending);
        exit(EXIT_FAILURE);
    }
    CHECK(output.state == state);
    CHECK(output.charge_allowed == charge);
    CHECK(output.discharge_allowed == discharge);
}

static void test_init_and_configuration(void)
{
    BmsConfig config = bms_config_default();
    BmsContext context = {0};
    BmsMeasurements measurements = normal_measurements();
    BmsOutput output;

    CHECK(!bms_step(&context, &measurements, 0.0, &output));
    CHECK(!bms_init(NULL, &config));
    CHECK(!bms_init(&context, NULL));
    config.capacity_ah = 0.0;
    CHECK(!bms_init(&context, &config));
    config = bms_config_default();
    config.initial_soc = 1.01;
    CHECK(!bms_init(&context, &config));
    config = bms_config_default();
    config.cell_hysteresis_v = 0.8;
    CHECK(!bms_init(&context, &config));
    config = bms_config_default();
    config.recovery_s = NAN;
    CHECK(!bms_init(&context, &config));

    config = bms_config_default();
    config.initial_soc = 0.37;
    config.cell_uv_v = 3.3;
    config.debounce_s = 0.0;
    config.recovery_s = 0.0;
    CHECK(bms_init(&context, &config));
    CHECK(!bms_step(&context, NULL, 0.0, &output));
    CHECK(!bms_step(&context, &measurements, 0.0, NULL));
    CHECK(bms_step(&context, &measurements, 0.0, &output));
    CHECK(output.soc == config.initial_soc);
    measurements.cell_voltage_v[2] = 3.2;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 0.0, BMS_FAULT_CELL_UV, 0U,
               BMS_STATE_FAULT, true, false);
    measurements = normal_measurements();
    check_step(&context, &measurements, 0.0, 0U, 0U, BMS_STATE_NORMAL, true, true);
}

static void test_soc_sign_and_saturation(void)
{
    BmsConfig config = bms_config_default();
    BmsContext context;
    BmsMeasurements measurements = normal_measurements();
    BmsOutput output;
    CHECK(bms_init(&context, &config));

    measurements.current_a = 3.0;
    CHECK(bms_step(&context, &measurements, 0.0, &output));
    CHECK(output.soc == config.initial_soc);
    CHECK(bms_step(&context, &measurements, 3.0, &output));
    CHECK(fabs(output.soc - (config.initial_soc - 9.0 / 10800.0)) < 1e-12);
    measurements.current_a = -3.0;
    CHECK(bms_step(&context, &measurements, 3.0, &output));
    CHECK(fabs(output.soc - config.initial_soc) < 1e-12);

    config.capacity_ah = 0.001;
    CHECK(bms_init(&context, &config));
    CHECK(bms_step(&context, &measurements, 2.0, &output));
    CHECK(output.soc == 1.0);
    measurements.current_a = 3.0;
    CHECK(bms_step(&context, &measurements, 2.0, &output));
    CHECK(output.soc == 0.0);
}

static void test_voltage_debounce_hysteresis_and_recovery(void)
{
    const BmsConfig config = bms_config_default();
    BmsContext context;
    BmsMeasurements measurements = normal_measurements();
    CHECK(bms_init(&context, &config));

    measurements.cell_voltage_v[3] = config.cell_uv_v;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 0.0, 0U, BMS_FAULT_CELL_UV,
               BMS_STATE_WARNING, true, false);
    check_step(&context, &measurements, 0.5, 0U, BMS_FAULT_CELL_UV,
               BMS_STATE_WARNING, true, false);

    measurements = normal_measurements();
    check_step(&context, &measurements, 0.5, 0U, 0U, BMS_STATE_NORMAL, true, true);

    measurements.cell_voltage_v[3] = config.cell_uv_v - 0.01;
    sync_pack_voltage(&measurements);
    for (unsigned sample = 0; sample < 19U; ++sample) {
        check_step(&context, &measurements, 0.1, 0U, BMS_FAULT_CELL_UV,
                   BMS_STATE_WARNING, true, false);
    }
    check_step(&context, &measurements, 0.1, BMS_FAULT_CELL_UV, 0U, BMS_STATE_FAULT, true, false);

    measurements.cell_voltage_v[3] = config.cell_uv_v + config.cell_hysteresis_v;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 5.0, BMS_FAULT_CELL_UV, 0U, BMS_STATE_FAULT, true, false);

    measurements = normal_measurements();
    check_step(&context, &measurements, 1.5, BMS_FAULT_CELL_UV, 0U, BMS_STATE_FAULT, true, false);
    measurements.cell_voltage_v[3] = config.cell_uv_v + 0.02;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 0.5, BMS_FAULT_CELL_UV, 0U, BMS_STATE_FAULT, true, false);

    measurements = normal_measurements();
    check_step(&context, &measurements, 2.0, BMS_FAULT_CELL_UV, 0U, BMS_STATE_FAULT, true, false);
    check_step(&context, &measurements, 1.0, 0U, 0U, BMS_STATE_NORMAL, true, true);

    measurements.cell_voltage_v[1] = config.cell_ov_v;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 1.0, 0U, BMS_FAULT_CELL_OV,
               BMS_STATE_WARNING, false, true);
    check_step(&context, &measurements, 1.0, BMS_FAULT_CELL_OV, 0U, BMS_STATE_FAULT, false, true);
    measurements.cell_voltage_v[1] = config.cell_ov_v - config.cell_hysteresis_v;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 5.0, BMS_FAULT_CELL_OV, 0U, BMS_STATE_FAULT, false, true);
}

static void test_current_temperature_and_concurrent_faults(void)
{
    const BmsConfig config = bms_config_default();
    BmsContext context;
    BmsMeasurements measurements = normal_measurements();
    CHECK(bms_init(&context, &config));

    measurements.current_a = -config.charge_limit_a;
    check_step(&context, &measurements, 1.0, 0U, BMS_FAULT_CHARGE_OC,
               BMS_STATE_WARNING, false, true);
    check_step(&context, &measurements, 1.0, BMS_FAULT_CHARGE_OC, 0U, BMS_STATE_FAULT, false, true);
    measurements.current_a = -(config.charge_limit_a - config.current_hysteresis_a);
    check_step(&context, &measurements, 5.0, BMS_FAULT_CHARGE_OC, 0U, BMS_STATE_FAULT, false, true);

    measurements.current_a = config.discharge_limit_a;
    measurements.temperature_c = config.overtemp_c;
    check_step(&context, &measurements, 1.0, BMS_FAULT_CHARGE_OC,
               BMS_FAULT_DISCHARGE_OC | BMS_FAULT_OVERTEMP, BMS_STATE_FAULT, false, false);
    check_step(&context, &measurements, 1.0,
               BMS_FAULT_CHARGE_OC | BMS_FAULT_DISCHARGE_OC | BMS_FAULT_OVERTEMP, 0U,
               BMS_STATE_FAULT, false, false);
    measurements.current_a = config.discharge_limit_a - config.current_hysteresis_a;
    measurements.temperature_c = config.overtemp_c - config.temperature_hysteresis_c;
    check_step(&context, &measurements, 5.0, BMS_FAULT_DISCHARGE_OC | BMS_FAULT_OVERTEMP, 0U,
               BMS_STATE_FAULT, false, false);

    measurements.temperature_c = config.overtemp_c - config.temperature_hysteresis_c - 1.0;
    check_step(&context, &measurements, 3.0, BMS_FAULT_DISCHARGE_OC, 0U,
               BMS_STATE_FAULT, true, false);
    measurements.current_a = 0.0;
    check_step(&context, &measurements, 3.0, 0U, 0U, BMS_STATE_NORMAL, true, true);
}

static void test_invalid_quality_range_and_timing(void)
{
    const BmsConfig config = bms_config_default();
    BmsContext context;
    BmsMeasurements measurements = normal_measurements();
    BmsOutput output;
    CHECK(bms_init(&context, &config));

    measurements.current_a = NAN;
    check_step(&context, &measurements, 1.0, 0U, BMS_FAULT_INVALID,
               BMS_STATE_WARNING, false, false);
    measurements.current_a = 2.0;
    measurements.sensors_valid = false;
    CHECK(bms_step(&context, &measurements, 1.0, &output));
    CHECK(output.active_faults == BMS_FAULT_INVALID);
    CHECK(output.soc == config.initial_soc);

    measurements = normal_measurements();
    measurements.pack_voltage_v = -1.0;
    check_step(&context, &measurements, 1.0, BMS_FAULT_INVALID, 0U,
               BMS_STATE_FAULT, false, false);
    measurements = normal_measurements();
    measurements.cell_voltage_v[3] = INFINITY;
    check_step(&context, &measurements, 1.0, BMS_FAULT_INVALID, 0U,
               BMS_STATE_FAULT, false, false);

    measurements = normal_measurements();
    check_step(&context, &measurements, 2.0, BMS_FAULT_INVALID, 0U,
               BMS_STATE_FAULT, false, false);
    check_step(&context, &measurements, 1.0, 0U, 0U, BMS_STATE_NORMAL, true, true);

    check_step(&context, &measurements, -0.1, 0U, BMS_FAULT_INVALID,
               BMS_STATE_WARNING, false, false);
    check_step(&context, &measurements, config.max_step_s + 1.0, 0U, BMS_FAULT_INVALID,
               BMS_STATE_WARNING, false, false);
    check_step(&context, &measurements, NAN, 0U, BMS_FAULT_INVALID,
               BMS_STATE_WARNING, false, false);
    check_step(&context, &measurements, 0.0, 0U, 0U, BMS_STATE_NORMAL, true, true);

    measurements.cell_voltage_v[0] = 2.79;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 2.0, BMS_FAULT_CELL_UV, 0U, BMS_STATE_FAULT, true, false);
    measurements = normal_measurements();
    check_step(&context, &measurements, 2.0, BMS_FAULT_CELL_UV, 0U, BMS_STATE_FAULT, true, false);
    measurements.sensors_valid = false;
    check_step(&context, &measurements, 1.0, BMS_FAULT_CELL_UV, BMS_FAULT_INVALID,
               BMS_STATE_FAULT, false, false);
    measurements.sensors_valid = true;
    check_step(&context, &measurements, 2.0, BMS_FAULT_CELL_UV, 0U, BMS_STATE_FAULT, true, false);
    check_step(&context, &measurements, 1.0, 0U, 0U, BMS_STATE_NORMAL, true, true);
}

static void test_pack_sum_offset(void)
{
    const BmsConfig config = bms_config_default();
    BmsContext context;
    BmsMeasurements measurements = normal_measurements();
    BmsOutput output;
    CHECK(bms_init(&context, &config));

    measurements.current_a = 3.0;
    measurements.cell_voltage_v[1] = 3.95;
    check_step(&context, &measurements, 1.0, 0U, BMS_FAULT_PLAUSIBILITY,
               BMS_STATE_WARNING, false, false);
    CHECK(bms_step(&context, &measurements, 1.0, &output));
    CHECK(output.active_faults == BMS_FAULT_PLAUSIBILITY);
    CHECK(output.soc == config.initial_soc);

    measurements.cell_voltage_v[1] = 3.82;
    check_step(&context, &measurements, 5.0, BMS_FAULT_PLAUSIBILITY, 0U,
               BMS_STATE_FAULT, false, false);
    measurements = normal_measurements();
    check_step(&context, &measurements, 3.0, 0U, 0U, BMS_STATE_NORMAL, true, true);
}

static void test_stuck_cell_and_excitation(void)
{
    const BmsConfig config = bms_config_default();
    BmsContext context;
    BmsMeasurements measurements = normal_measurements();
    CHECK(bms_init(&context, &config));

    for (unsigned sample = 0; sample < 6U; ++sample) {
        check_step(&context, &measurements, 1.0, 0U, 0U, BMS_STATE_NORMAL, true, true);
    }
    measurements.cell_voltage_v[0] -= 0.05;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 3.0, 0U, 0U, BMS_STATE_NORMAL, true, true);
    measurements.cell_voltage_v[2] -= 0.05;
    measurements.cell_voltage_v[3] -= 0.05;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 3.0, 0U, 0U, BMS_STATE_NORMAL, true, true);
    measurements.pack_voltage_v -= 0.05; /* Pack sensor follows the true change of cell 2. */
    check_step(&context, &measurements, 1.0, 0U, BMS_FAULT_STUCK,
               BMS_STATE_WARNING, false, false);
    check_step(&context, &measurements, 1.0, BMS_FAULT_STUCK, 0U,
               BMS_STATE_FAULT, false, false);

    measurements = normal_measurements();
    check_step(&context, &measurements, 5.0, BMS_FAULT_STUCK, 0U,
               BMS_STATE_FAULT, false, false);
    measurements.cell_voltage_v[1] += 0.01;
    sync_pack_voltage(&measurements);
    check_step(&context, &measurements, 2.0, BMS_FAULT_STUCK, 0U,
               BMS_STATE_FAULT, false, false);
    check_step(&context, &measurements, 1.0, 0U, 0U, BMS_STATE_NORMAL, true, true);
}

int main(void)
{
    test_init_and_configuration();
    test_soc_sign_and_saturation();
    test_voltage_debounce_hysteresis_and_recovery();
    test_current_temperature_and_concurrent_faults();
    test_invalid_quality_range_and_timing();
    test_pack_sum_offset();
    test_stuck_cell_and_excitation();
    puts("BMS configuration, SOC, protections, data diagnostics, and recovery passed");
    return EXIT_SUCCESS;
}
