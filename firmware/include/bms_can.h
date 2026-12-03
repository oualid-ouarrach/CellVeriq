#ifndef CELLVERIQ_BMS_CAN_H
#define CELLVERIQ_BMS_CAN_H

#include <stdbool.h>
#include <stdint.h>

enum {
    BMS_CAN_CELLS_ID = 0x320,
    BMS_CAN_PACK_ID = 0x321,
    BMS_CAN_SOC_ID = 0x322,
    BMS_CAN_FAULTS_ID = 0x323,
    BMS_CAN_PERIOD_MS = 100
};

/* Standard Classic CAN data frame. The transport handles extended/RTR/error flags. */
typedef struct {
    uint16_t id;
    uint8_t dlc;
    uint8_t data[8];
} BmsCanFrame;

typedef struct {
    uint16_t cell_mv[4];
} BmsCanCells;

typedef struct {
    uint16_t pack_voltage_mv;
    int16_t current_ca;     /* 0.01 A per count; discharge is positive. */
    int16_t temperature_dc; /* 0.1 degrees Celsius per count. */
    bool measurements_valid;
    uint8_t sample_counter;
} BmsCanPack;

typedef struct {
    uint16_t soc_centi_percent; /* 0.01% per count, 0..10000. */
    uint8_t state;            /* 0 NORMAL, 1 WARNING, 2 FAULT. */
    bool charge_allowed;
    bool discharge_allowed;
} BmsCanSoc;

typedef struct {
    uint8_t active_mask;
    uint8_t pending_mask;
} BmsCanFaults;

/* All codecs return false for null pointers or invalid values/frames.
 * On failure the output argument is left untouched. */
bool bms_can_encode_cells(const BmsCanCells *cells, BmsCanFrame *frame);
bool bms_can_decode_cells(const BmsCanFrame *frame, BmsCanCells *cells);
bool bms_can_encode_pack(const BmsCanPack *pack, BmsCanFrame *frame);
bool bms_can_decode_pack(const BmsCanFrame *frame, BmsCanPack *pack);
bool bms_can_encode_soc(const BmsCanSoc *soc, BmsCanFrame *frame);
bool bms_can_decode_soc(const BmsCanFrame *frame, BmsCanSoc *soc);
bool bms_can_encode_faults(const BmsCanFaults *faults, BmsCanFrame *frame);
bool bms_can_decode_faults(const BmsCanFrame *frame, BmsCanFaults *faults);

#endif
