#include "bms.h"
#include "bms_can.h"

#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LINE_SIZE 4096
#define ID_SIZE 64
#define REQUIRE_COLUMNS 12

static const char csv_header[] =
    "scenario_id,time_s,initial_soc_ref,meas_current_a,meas_cell_v1_v,"
    "meas_cell_v2_v,meas_cell_v3_v,meas_cell_v4_v,meas_pack_v,meas_temp_c,"
    "meas_sensors_valid,fault_label";

typedef struct {
    const char *id;
    const char *label;
    uint16_t fault;
} Expectation;

static const Expectation scenarios[] = {
    {"normal_charge", "none", 0},
    {"normal_discharge", "none", 0},
    {"cell_undervoltage", "cell_undervoltage", BMS_FAULT_CELL_UV},
    {"cell_overvoltage", "cell_overvoltage", BMS_FAULT_CELL_OV},
    {"discharge_overcurrent", "discharge_overcurrent", BMS_FAULT_DISCHARGE_OC},
    {"charge_overcurrent", "charge_overcurrent", BMS_FAULT_CHARGE_OC},
    {"overtemperature", "overtemperature", BMS_FAULT_OVERTEMP},
    {"invalid_measurement", "invalid_measurement", BMS_FAULT_INVALID},
    {"sensor_offset", "sensor_offset", BMS_FAULT_PLAUSIBILITY},
    {"sensor_stuck", "sensor_stuck", BMS_FAULT_STUCK},
    {"fault_recovery", "cell_undervoltage", BMS_FAULT_CELL_UV}
};
#define SCENARIO_COUNT (sizeof(scenarios) / sizeof(scenarios[0]))

typedef struct {
    const char *id;
    double time_s;
    double initial_soc;
    BmsMeasurements measurements;
    const char *label;
} Sample;

typedef struct {
    char id[ID_SIZE];
    BmsContext context;
    double initial_soc;
    double time_s;
    unsigned rows;
    unsigned fault_rows;
    unsigned sample_count;
    bool matched_label;
    bool matched_fault;
    bool had_anomaly;
    BmsOutput output;
} Replay;

static bool chop_line(char *line, FILE *file)
{
    size_t length = strlen(line);
    if (length == LINE_SIZE - 1 && line[length - 1] != '\n' && !feof(file)) {
        return false;
    }
    line[strcspn(line, "\r\n")] = '\0';
    return true;
}

static bool number(const char *field, double *value)
{
    char *end;
    if (strcmp(field, "NaN") == 0) {
        *value = NAN;
        return true;
    }
    errno = 0;
    *value = strtod(field, &end);
    return end != field && *end == '\0' && errno != ERANGE && isfinite(*value);
}

static bool parse_row(char *line, Sample *sample)
{
    const char *columns[REQUIRE_COLUMNS];
    char *field = line;
    for (size_t index = 0; index < REQUIRE_COLUMNS; ++index) {
        char *comma = strchr(field, ',');
        columns[index] = field;
        if (comma != NULL) {
            *comma = '\0';
            field = comma + 1;
        } else if (index != REQUIRE_COLUMNS - 1) {
            return false;
        }
        if (columns[index][0] == '\0') {
            return false;
        }
    }

    sample->id = columns[0];
    sample->label = columns[11];
    if (strlen(sample->id) >= ID_SIZE ||
        sample->id[strspn(sample->id, "abcdefghijklmnopqrstuvwxyz"
                                      "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")] != '\0' ||
        !number(columns[1], &sample->time_s) || !isfinite(sample->time_s) ||
        !number(columns[2], &sample->initial_soc) || !isfinite(sample->initial_soc) ||
        sample->initial_soc < 0.0 || sample->initial_soc > 1.0 ||
        !number(columns[3], &sample->measurements.current_a) ||
        !number(columns[8], &sample->measurements.pack_voltage_v) ||
        !number(columns[9], &sample->measurements.temperature_c) ||
        (strcmp(columns[10], "0") != 0 && strcmp(columns[10], "1") != 0)) {
        return false;
    }
    for (size_t cell = 0; cell < BMS_CELL_COUNT; ++cell) {
        if (!number(columns[4 + cell], &sample->measurements.cell_voltage_v[cell])) {
            return false;
        }
    }
    sample->measurements.sensors_valid = columns[10][0] == '1';
    return true;
}

static long quantize(double value, double scale, long low, long high, bool *valid)
{
    const double scaled = value * scale;
    if (!isfinite(scaled) || scaled < (double)low || scaled > (double)high) {
        *valid = false;
        return 0;
    }
    return lround(scaled);
}

/* Exercise the wire contract with actual replay outputs. An unrepresentable
 * measurement has a zero placeholder and marks the pack frame invalid. */
static bool check_can(const Replay *replay, const BmsMeasurements *measurements)
{
    BmsCanCells cells, decoded_cells;
    BmsCanPack pack, decoded_pack;
    BmsCanSoc soc, decoded_soc;
    BmsCanFaults faults, decoded_faults;
    BmsCanFrame frame;
    bool valid = measurements->sensors_valid;

    for (size_t cell = 0; cell < BMS_CELL_COUNT; ++cell) {
        cells.cell_mv[cell] = (uint16_t)quantize(measurements->cell_voltage_v[cell],
                                                1000.0, 0, UINT16_MAX, &valid);
    }
    pack.pack_voltage_mv = (uint16_t)quantize(measurements->pack_voltage_v, 1000.0,
                                             0, UINT16_MAX, &valid);
    pack.current_ca = (int16_t)quantize(measurements->current_a, 100.0,
                                       INT16_MIN, INT16_MAX, &valid);
    pack.temperature_dc = (int16_t)quantize(measurements->temperature_c, 10.0,
                                           INT16_MIN, INT16_MAX, &valid);
    pack.measurements_valid = valid &&
        ((replay->output.active_faults | replay->output.pending_faults) &
         BMS_FAULT_INVALID) == 0;
    pack.sample_counter = (uint8_t)replay->sample_count;
    if (!isfinite(replay->output.soc) || replay->output.soc < 0.0 ||
        replay->output.soc > 1.0 ||
        (replay->output.active_faults | replay->output.pending_faults) > UINT8_MAX) {
        return false;
    }
    soc.soc_centi_percent = (uint16_t)lround(replay->output.soc * 10000.0);
    soc.state = (uint8_t)replay->output.state;
    soc.charge_allowed = replay->output.charge_allowed;
    soc.discharge_allowed = replay->output.discharge_allowed;
    faults.active_mask = (uint8_t)replay->output.active_faults;
    faults.pending_mask = (uint8_t)replay->output.pending_faults;

    return bms_can_encode_cells(&cells, &frame) &&
           bms_can_decode_cells(&frame, &decoded_cells) &&
           memcmp(cells.cell_mv, decoded_cells.cell_mv, sizeof(cells.cell_mv)) == 0 &&
           bms_can_encode_pack(&pack, &frame) &&
           bms_can_decode_pack(&frame, &decoded_pack) &&
           pack.pack_voltage_mv == decoded_pack.pack_voltage_mv &&
           pack.current_ca == decoded_pack.current_ca &&
           pack.temperature_dc == decoded_pack.temperature_dc &&
           pack.measurements_valid == decoded_pack.measurements_valid &&
           pack.sample_counter == decoded_pack.sample_counter &&
           bms_can_encode_soc(&soc, &frame) &&
           bms_can_decode_soc(&frame, &decoded_soc) &&
           soc.soc_centi_percent == decoded_soc.soc_centi_percent &&
           soc.state == decoded_soc.state &&
           soc.charge_allowed == decoded_soc.charge_allowed &&
           soc.discharge_allowed == decoded_soc.discharge_allowed &&
           bms_can_encode_faults(&faults, &frame) &&
           bms_can_decode_faults(&frame, &decoded_faults) &&
           faults.active_mask == decoded_faults.active_mask &&
           faults.pending_mask == decoded_faults.pending_mask;
}

static bool start_scenario(Replay *replay, const Sample *sample)
{
    BmsConfig config = bms_config_default();
    if (sample->time_s != 0.0) {
        return false;
    }
    memset(replay, 0, sizeof(*replay));
    strcpy(replay->id, sample->id);
    replay->initial_soc = sample->initial_soc;
    config.initial_soc = sample->initial_soc;
    return bms_init(&replay->context, &config);
}

static bool step_scenario(Replay *replay, const Sample *sample, const Expectation *expected)
{
    const double dt_s = sample->time_s - replay->time_s;
    if (sample->initial_soc != replay->initial_soc ||
        (replay->rows > 0 && dt_s <= 0.0) ||
        !bms_step(&replay->context, &sample->measurements, dt_s, &replay->output) ||
        !check_can(replay, &sample->measurements)) {
        return false;
    }
    if (expected != NULL && strcmp(sample->label, expected->label) == 0) {
        replay->matched_label = true;
        replay->matched_fault |= (replay->output.active_faults & expected->fault) != 0;
    }
    replay->time_s = sample->time_s;
    ++replay->rows;
    ++replay->sample_count;
    if (replay->output.state == BMS_STATE_FAULT) {
        ++replay->fault_rows;
    }
    replay->had_anomaly |= replay->output.state != BMS_STATE_NORMAL;
    return true;
}

static bool finish_scenario(const Replay *replay, const Expectation *expected)
{
    printf("%s rows=%u fault_rows=%u final_soc=%.6f final_state=%d final_faults=0x%02X\n",
           replay->id, replay->rows, replay->fault_rows, replay->output.soc,
           (int)replay->output.state, (unsigned)replay->output.active_faults);
    if (expected == NULL) {
        return true;
    }
    if (!replay->matched_label) {
        return false;
    }
    if (expected->fault == 0) {
        const double change = replay->output.soc - replay->initial_soc;
        return !replay->had_anomaly &&
            (strcmp(replay->id, "normal_charge") == 0 ? change > 0.0 : change < 0.0);
    }
    return replay->matched_fault &&
        (strcmp(replay->id, "fault_recovery") != 0 ||
         (replay->output.state == BMS_STATE_NORMAL &&
          replay->output.charge_allowed && replay->output.discharge_allowed));
}

static bool read_scenarios(FILE *file, bool verify, unsigned *line_number)
{
    char line[LINE_SIZE];
    bool seen[SCENARIO_COUNT] = {false};
    const Expectation *expected = NULL;
    Replay replay = {0};
    *line_number = 1;
    if (fgets(line, sizeof(line), file) == NULL || !chop_line(line, file) ||
        strncmp(line, csv_header, sizeof(csv_header) - 1) != 0 ||
        (line[sizeof(csv_header) - 1] != '\0' && line[sizeof(csv_header) - 1] != ',')) {
        return false;
    }
    while (fgets(line, sizeof(line), file) != NULL) {
        Sample sample;
        ++*line_number;
        if (!chop_line(line, file) || !parse_row(line, &sample)) {
            return false;
        }
        if (strcmp(sample.id, replay.id) != 0) {
            if (replay.rows != 0 && !finish_scenario(&replay, expected)) {
                return false;
            }
            if (verify) {
                size_t index = 0;
                while (index < SCENARIO_COUNT && strcmp(sample.id, scenarios[index].id) != 0) {
                    ++index;
                }
                if (index == SCENARIO_COUNT || seen[index]) {
                    return false;
                }
                seen[index] = true;
                expected = &scenarios[index];
            }
            if (!start_scenario(&replay, &sample)) {
                return false;
            }
        }
        if (!step_scenario(&replay, &sample, expected)) {
            return false;
        }
    }
    if (ferror(file) || replay.rows == 0 || !finish_scenario(&replay, expected)) {
        return false;
    }
    if (verify) {
        for (size_t index = 0; index < SCENARIO_COUNT; ++index) {
            if (!seen[index]) {
                fprintf(stderr, "Missing scenario %s\n", scenarios[index].id);
                return false;
            }
        }
        puts("Verified Phase 1 fault expectations and CAN round trips.");
    }
    return true;
}

int main(int argc, char **argv)
{
    const bool verify = argc == 3 && strcmp(argv[1], "--verify") == 0;
    if ((!verify && argc != 2) || (argc == 2 && strcmp(argv[1], "--verify") == 0)) {
        fprintf(stderr, "Usage: bms_replay [--verify] DATASET.csv\n");
        return 2;
    }
    const char *path = argv[argc - 1];
    FILE *file = fopen(path, "r");
    if (file == NULL) {
        perror(path);
        return 2;
    }
    unsigned line_number;
    const bool ok = read_scenarios(file, verify, &line_number);
    fclose(file);
    if (!ok) {
        fprintf(stderr, "%s:%u: Invalid replay input or scenario expectation failed\n",
                path, line_number);
        return 1;
    }
    return 0;
}
