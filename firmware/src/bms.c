#include "bms.h"

#include <float.h>
#include <math.h>
#include <stddef.h>

#define CELL_MEAS_MAX_V 6.0
#define PACK_MEAS_MAX_V (BMS_CELL_COUNT * CELL_MEAS_MAX_V)
#define CURRENT_MEAS_MAX_A 500.0
#define TEMPERATURE_MEAS_MIN_C (-80.0)
#define TEMPERATURE_MEAS_MAX_C 150.0

#define FAULT_DATA (BMS_FAULT_INVALID | BMS_FAULT_PLAUSIBILITY | BMS_FAULT_STUCK)
#define FAULT_COMMON_INHIBIT (FAULT_DATA | BMS_FAULT_OVERTEMP)

BmsConfig bms_config_default(void)
{
    const BmsConfig config = {
        .capacity_ah = 3.0,
        .initial_soc = 0.65,
        .cell_uv_v = 2.8,
        .cell_ov_v = 4.2,
        .discharge_limit_a = 8.0,
        .charge_limit_a = 4.0,
        .overtemp_c = 55.0,
        .cell_hysteresis_v = 0.05,
        .current_hysteresis_a = 0.5,
        .temperature_hysteresis_c = 3.0,
        .pack_sum_tolerance_v = 0.20,
        .pack_sum_hysteresis_v = 0.05,
        .stuck_cell_tolerance_v = 1e-6,
        .stuck_peer_excitation_v = 0.012,
        .debounce_s = 2.0,
        .recovery_s = 3.0,
        .max_step_s = 5.0
    };
    return config;
}

static bool in_range(double value, double minimum, double maximum)
{
    return isfinite(value) && value >= minimum && value <= maximum;
}

static bool valid_config(const BmsConfig *config)
{
    return isfinite(config->capacity_ah) && config->capacity_ah > 0.0
        && config->capacity_ah <= DBL_MAX / 3600.0
        && in_range(config->initial_soc, 0.0, 1.0)
        && in_range(config->cell_uv_v, 0.0, CELL_MEAS_MAX_V)
        && in_range(config->cell_ov_v, 0.0, CELL_MEAS_MAX_V)
        && in_range(config->cell_hysteresis_v, 0.0, CELL_MEAS_MAX_V)
        && config->cell_uv_v + config->cell_hysteresis_v
            < config->cell_ov_v - config->cell_hysteresis_v
        && in_range(config->discharge_limit_a, 0.0, CURRENT_MEAS_MAX_A)
        && in_range(config->charge_limit_a, 0.0, CURRENT_MEAS_MAX_A)
        && in_range(config->current_hysteresis_a, 0.0, CURRENT_MEAS_MAX_A)
        && config->current_hysteresis_a < config->discharge_limit_a
        && config->current_hysteresis_a < config->charge_limit_a
        && in_range(config->overtemp_c, TEMPERATURE_MEAS_MIN_C, TEMPERATURE_MEAS_MAX_C)
        && in_range(config->temperature_hysteresis_c, 0.0,
                    TEMPERATURE_MEAS_MAX_C - TEMPERATURE_MEAS_MIN_C)
        && config->overtemp_c - config->temperature_hysteresis_c > TEMPERATURE_MEAS_MIN_C
        && in_range(config->pack_sum_tolerance_v, 0.0, PACK_MEAS_MAX_V)
        && in_range(config->pack_sum_hysteresis_v, 0.0, PACK_MEAS_MAX_V)
        && config->pack_sum_hysteresis_v < config->pack_sum_tolerance_v
        && in_range(config->stuck_cell_tolerance_v, 0.0, CELL_MEAS_MAX_V)
        && in_range(config->stuck_peer_excitation_v, 0.0, CELL_MEAS_MAX_V)
        && config->stuck_cell_tolerance_v < config->stuck_peer_excitation_v
        && isfinite(config->debounce_s) && config->debounce_s >= 0.0
        && isfinite(config->recovery_s) && config->recovery_s >= 0.0
        && isfinite(config->max_step_s) && config->max_step_s > 0.0;
}

bool bms_init(BmsContext *context, const BmsConfig *config)
{
    BmsContext initial = {0};
    if (context == NULL) {
        return false;
    }
    if (config != NULL && valid_config(config)) {
        initial.config = *config;
        initial.soc = config->initial_soc;
        initial.initialized = true;
    }
    *context = initial;
    return initial.initialized;
}

static bool valid_measurements(const BmsMeasurements *measurements)
{
    if (!measurements->sensors_valid
        || !in_range(measurements->pack_voltage_v, 0.0, PACK_MEAS_MAX_V)
        || !in_range(measurements->current_a, -CURRENT_MEAS_MAX_A, CURRENT_MEAS_MAX_A)
        || !in_range(measurements->temperature_c, TEMPERATURE_MEAS_MIN_C,
                     TEMPERATURE_MEAS_MAX_C)) {
        return false;
    }
    for (unsigned cell = 0; cell < BMS_CELL_COUNT; ++cell) {
        if (!in_range(measurements->cell_voltage_v[cell], 0.0, CELL_MEAS_MAX_V)) {
            return false;
        }
    }
    return true;
}

static bool detect_stuck(BmsContext *context, const BmsMeasurements *measurements,
                         double pack_residual_v)
{
    const double excitation_v = context->config.stuck_peer_excitation_v;
    bool any_stuck = false;
    for (unsigned cell = 0; cell < BMS_CELL_COUNT; ++cell) {
        double *anchor_v = context->voltage_anchor_v[cell];
        if (!context->have_stuck_baseline
            || fabs(measurements->cell_voltage_v[cell] - anchor_v[cell])
                > context->config.stuck_cell_tolerance_v) {
            for (unsigned peer = 0; peer < BMS_CELL_COUNT; ++peer) {
                anchor_v[peer] = measurements->cell_voltage_v[peer];
            }
            context->stuck_evidence[cell] = false;
        } else if (!context->stuck_evidence[cell]) {
            unsigned rising = 0;
            unsigned falling = 0;
            for (unsigned peer = 0; peer < BMS_CELL_COUNT; ++peer) {
                const double change_v = measurements->cell_voltage_v[peer] - anchor_v[peer];
                if (change_v >= excitation_v) {
                    ++rising;
                } else if (change_v <= -excitation_v) {
                    ++falling;
                }
            }
            /* A held cell cannot count as a peer. The pack sensor corroborates the trend. */
            context->stuck_evidence[cell] = (rising >= 2U && pack_residual_v >= excitation_v)
                || (falling >= 2U && pack_residual_v <= -excitation_v);
        }
        any_stuck = any_stuck || context->stuck_evidence[cell];
    }
    context->have_stuck_baseline = true;
    return any_stuck;
}

static double hysteresis(const BmsContext *context, uint16_t fault, double offset)
{
    return (context->active_faults & fault) != 0U ? offset : 0.0;
}

static uint16_t detect_faults(BmsContext *context, const BmsMeasurements *measurements)
{
    const BmsConfig *config = &context->config;
    const double uv = config->cell_uv_v
        + hysteresis(context, BMS_FAULT_CELL_UV, config->cell_hysteresis_v);
    const double ov = config->cell_ov_v
        - hysteresis(context, BMS_FAULT_CELL_OV, config->cell_hysteresis_v);
    const double discharge_oc = config->discharge_limit_a
        - hysteresis(context, BMS_FAULT_DISCHARGE_OC, config->current_hysteresis_a);
    const double charge_oc = config->charge_limit_a
        - hysteresis(context, BMS_FAULT_CHARGE_OC, config->current_hysteresis_a);
    const double ot = config->overtemp_c
        - hysteresis(context, BMS_FAULT_OVERTEMP, config->temperature_hysteresis_c);
    const double pack_sum_limit_v = config->pack_sum_tolerance_v
        - hysteresis(context, BMS_FAULT_PLAUSIBILITY, config->pack_sum_hysteresis_v);
    uint16_t faults = 0U;
    double cell_sum_v = 0.0;

    for (unsigned cell = 0; cell < BMS_CELL_COUNT; ++cell) {
        const double cell_v = measurements->cell_voltage_v[cell];
        cell_sum_v += cell_v;
        if (cell_v <= uv) {
            faults |= BMS_FAULT_CELL_UV;
        }
        if (cell_v >= ov) {
            faults |= BMS_FAULT_CELL_OV;
        }
    }
    if (measurements->current_a >= discharge_oc) {
        faults |= BMS_FAULT_DISCHARGE_OC;
    }
    if (measurements->current_a <= -charge_oc) {
        faults |= BMS_FAULT_CHARGE_OC;
    }
    if (measurements->temperature_c >= ot) {
        faults |= BMS_FAULT_OVERTEMP;
    }
    const double pack_residual_v = measurements->pack_voltage_v - cell_sum_v;
    if (fabs(pack_residual_v) > pack_sum_limit_v) {
        faults |= BMS_FAULT_PLAUSIBILITY;
    }
    if (detect_stuck(context, measurements, pack_residual_v)) {
        faults |= BMS_FAULT_STUCK;
    }
    return faults;
}

static bool duration_reached(double *elapsed_s, double dt_s, double required_s)
{
    if (dt_s >= required_s - *elapsed_s) {
        return true;
    }
    *elapsed_s += dt_s;
    return required_s - *elapsed_s <= 32.0 * DBL_EPSILON * required_s && *elapsed_s > 0.0;
}

static void update_fault_timers(BmsContext *context, uint16_t detected, double dt_s,
                                bool valid_timing)
{
    for (unsigned index = 0; index < BMS_FAULT_COUNT; ++index) {
        const uint16_t fault = (uint16_t)(UINT16_C(1) << index);
        const bool active = (context->active_faults & fault) != 0U;
        const bool present = (detected & fault) != 0U;
        double *elapsed_s = &context->fault_elapsed_s[index];

        if (!valid_timing) {
            *elapsed_s = 0.0;
        }
        if (active == present
            || (fault != BMS_FAULT_INVALID && (detected & BMS_FAULT_INVALID) != 0U)) {
            *elapsed_s = 0.0;
            continue;
        }

        const double limit_s = active ? context->config.recovery_s : context->config.debounce_s;
        if (duration_reached(elapsed_s, dt_s, limit_s)) {
            context->active_faults ^= fault;
            *elapsed_s = 0.0;
        }
    }
}

bool bms_step(BmsContext *context, const BmsMeasurements *measurements, double dt_s,
              BmsOutput *output)
{
    if (context == NULL || measurements == NULL || output == NULL || !context->initialized) {
        return false;
    }

    const bool valid_timing = in_range(dt_s, 0.0, context->config.max_step_s);
    const bool valid = valid_timing && valid_measurements(measurements);
    const uint16_t detected = valid ? detect_faults(context, measurements) : BMS_FAULT_INVALID;
    /* A bad timestamp cannot provide evidence about how long a fault lasted. */
    update_fault_timers(context, detected, valid_timing ? dt_s : 0.0, valid_timing);

    const uint16_t inhibited = detected | context->active_faults;
    if ((inhibited & FAULT_DATA) == 0U && dt_s > 0.0) {
        const double delta_soc = (measurements->current_a / 3600.0) * dt_s
            / context->config.capacity_ah;
        context->soc = fmin(1.0, fmax(0.0, context->soc - delta_soc));
    }

    output->soc = context->soc;
    output->active_faults = context->active_faults;
    output->pending_faults = detected & (uint16_t)~context->active_faults;
    output->state = BMS_STATE_NORMAL;
    if (output->active_faults != 0U) {
        output->state = BMS_STATE_FAULT;
    } else if (output->pending_faults != 0U) {
        output->state = BMS_STATE_WARNING;
    }
    output->charge_allowed = (inhibited & (FAULT_COMMON_INHIBIT | BMS_FAULT_CELL_OV
                                           | BMS_FAULT_CHARGE_OC)) == 0U;
    output->discharge_allowed = (inhibited & (FAULT_COMMON_INHIBIT | BMS_FAULT_CELL_UV
                                              | BMS_FAULT_DISCHARGE_OC)) == 0U;
    return true;
}
