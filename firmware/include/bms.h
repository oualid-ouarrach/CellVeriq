#ifndef CELLVERIQ_BMS_H
#define CELLVERIQ_BMS_H

#include <stdbool.h>
#include <stdint.h>

#define BMS_CELL_COUNT 4
#define BMS_FAULT_COUNT 8

#define BMS_FAULT_CELL_UV       UINT16_C(0x01)
#define BMS_FAULT_CELL_OV       UINT16_C(0x02)
#define BMS_FAULT_DISCHARGE_OC  UINT16_C(0x04)
#define BMS_FAULT_CHARGE_OC     UINT16_C(0x08)
#define BMS_FAULT_OVERTEMP      UINT16_C(0x10)
#define BMS_FAULT_INVALID       UINT16_C(0x20)
#define BMS_FAULT_PLAUSIBILITY  UINT16_C(0x40)
#define BMS_FAULT_STUCK         UINT16_C(0x80)

typedef enum {
    BMS_STATE_NORMAL = 0,
    BMS_STATE_WARNING = 1,
    BMS_STATE_FAULT = 2
} BmsState;

typedef struct {
    double capacity_ah;
    double initial_soc;              /* Fraction in [0, 1]. */
    double cell_uv_v;
    double cell_ov_v;
    double discharge_limit_a;       /* Positive magnitude. */
    double charge_limit_a;          /* Positive magnitude. */
    double overtemp_c;
    double cell_hysteresis_v;
    double current_hysteresis_a;
    double temperature_hysteresis_c;
    double pack_sum_tolerance_v;    /* Independent pack voltage vs. sum of cells. */
    double pack_sum_hysteresis_v;
    double stuck_cell_tolerance_v;
    double stuck_peer_excitation_v;
    double debounce_s;
    double recovery_s;
    double max_step_s;
} BmsConfig;

typedef struct {
    double cell_voltage_v[BMS_CELL_COUNT];
    double pack_voltage_v;
    double current_a;              /* Positive discharge, negative charge. */
    double temperature_c;
    bool sensors_valid;            /* Acquisition quality for this sample. */
} BmsMeasurements;

typedef struct {
    double soc;                    /* Fraction in [0, 1]. */
    uint16_t active_faults;
    uint16_t pending_faults;
    BmsState state;
    bool charge_allowed;
    bool discharge_allowed;
} BmsOutput;

/* Caller-owned storage. Only the BMS functions may change these fields. */
typedef struct {
    BmsConfig config;
    double soc;
    double fault_elapsed_s[BMS_FAULT_COUNT];
    double voltage_anchor_v[BMS_CELL_COUNT][BMS_CELL_COUNT];
    bool stuck_evidence[BMS_CELL_COUNT];
    uint16_t active_faults;
    bool have_stuck_baseline;
    bool initialized;
} BmsContext;

BmsConfig bms_config_default(void);
bool bms_init(BmsContext *context, const BmsConfig *config);

/*
 * Process one sample. dt_s is the length of the interval ending at the sample.
 * dt_s == 0 evaluates instantaneous status without integrating time.
 * Returns false for an API error; invalid sensor data is reported in output.
 */
bool bms_step(BmsContext *context, const BmsMeasurements *measurements, double dt_s,
              BmsOutput *output);

#endif
