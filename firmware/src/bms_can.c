#include "bms_can.h"

#include <stddef.h>

enum {
    CELLS_DLC = 8,
    PACK_DLC = 8,
    SOC_DLC = 4,
    FAULTS_DLC = 2,
    SOC_MAX = 10000,
    STATE_MAX = 2,
    CHARGE_PERMISSION_BIT = 1,
    DISCHARGE_PERMISSION_BIT = 2,
    PERMISSION_MASK = CHARGE_PERMISSION_BIT | DISCHARGE_PERMISSION_BIT
};

static void put_u16(uint8_t *bytes, uint16_t value)
{
    bytes[0] = (uint8_t)(value & 0xffu);
    bytes[1] = (uint8_t)(value >> 8);
}

static uint16_t get_u16(const uint8_t *bytes)
{
    return (uint16_t)((uint16_t)bytes[0] | ((uint16_t)bytes[1] << 8));
}

static int16_t get_i16(const uint8_t *bytes)
{
    const uint16_t raw = get_u16(bytes);
    if (raw > INT16_MAX) {
        return (int16_t)((int32_t)raw - INT32_C(65536));
    }
    return (int16_t)raw;
}

static bool has_header(const BmsCanFrame *frame, uint16_t id, uint8_t dlc)
{
    return frame != NULL && frame->id == id && frame->dlc == dlc;
}

bool bms_can_encode_cells(const BmsCanCells *cells, BmsCanFrame *frame)
{
    BmsCanFrame encoded = {BMS_CAN_CELLS_ID, CELLS_DLC, {0}};
    if (cells == NULL || frame == NULL) {
        return false;
    }
    for (size_t i = 0; i < 4; ++i) {
        put_u16(&encoded.data[2u * i], cells->cell_mv[i]);
    }
    *frame = encoded;
    return true;
}

bool bms_can_decode_cells(const BmsCanFrame *frame, BmsCanCells *cells)
{
    if (cells == NULL || !has_header(frame, BMS_CAN_CELLS_ID, CELLS_DLC)) {
        return false;
    }
    for (size_t i = 0; i < 4; ++i) {
        cells->cell_mv[i] = get_u16(&frame->data[2u * i]);
    }
    return true;
}

bool bms_can_encode_pack(const BmsCanPack *pack, BmsCanFrame *frame)
{
    BmsCanFrame encoded = {BMS_CAN_PACK_ID, PACK_DLC, {0}};
    if (pack == NULL || frame == NULL) {
        return false;
    }
    put_u16(&encoded.data[0], pack->pack_voltage_mv);
    put_u16(&encoded.data[2], (uint16_t)pack->current_ca);
    put_u16(&encoded.data[4], (uint16_t)pack->temperature_dc);
    encoded.data[6] = (uint8_t)pack->measurements_valid;
    encoded.data[7] = pack->sample_counter;
    *frame = encoded;
    return true;
}

bool bms_can_decode_pack(const BmsCanFrame *frame, BmsCanPack *pack)
{
    if (pack == NULL || !has_header(frame, BMS_CAN_PACK_ID, PACK_DLC) || frame->data[6] > 1u) {
        return false;
    }
    pack->pack_voltage_mv = get_u16(&frame->data[0]);
    pack->current_ca = get_i16(&frame->data[2]);
    pack->temperature_dc = get_i16(&frame->data[4]);
    pack->measurements_valid = frame->data[6] != 0u;
    pack->sample_counter = frame->data[7];
    return true;
}

bool bms_can_encode_soc(const BmsCanSoc *soc, BmsCanFrame *frame)
{
    BmsCanFrame encoded = {BMS_CAN_SOC_ID, SOC_DLC, {0}};
    if (soc == NULL || frame == NULL || soc->soc_centi_percent > SOC_MAX || soc->state > STATE_MAX) {
        return false;
    }
    put_u16(&encoded.data[0], soc->soc_centi_percent);
    encoded.data[2] = soc->state;
    if (soc->charge_allowed) {
        encoded.data[3] |= CHARGE_PERMISSION_BIT;
    }
    if (soc->discharge_allowed) {
        encoded.data[3] |= DISCHARGE_PERMISSION_BIT;
    }
    *frame = encoded;
    return true;
}

bool bms_can_decode_soc(const BmsCanFrame *frame, BmsCanSoc *soc)
{
    uint16_t raw_soc;
    if (soc == NULL || !has_header(frame, BMS_CAN_SOC_ID, SOC_DLC)) {
        return false;
    }
    raw_soc = get_u16(&frame->data[0]);
    if (raw_soc > SOC_MAX || frame->data[2] > STATE_MAX || (frame->data[3] & ~PERMISSION_MASK) != 0) {
        return false;
    }
    soc->soc_centi_percent = raw_soc;
    soc->state = frame->data[2];
    soc->charge_allowed = (frame->data[3] & CHARGE_PERMISSION_BIT) != 0u;
    soc->discharge_allowed = (frame->data[3] & DISCHARGE_PERMISSION_BIT) != 0u;
    return true;
}

bool bms_can_encode_faults(const BmsCanFaults *faults, BmsCanFrame *frame)
{
    BmsCanFrame encoded = {BMS_CAN_FAULTS_ID, FAULTS_DLC, {0}};
    if (faults == NULL || frame == NULL) {
        return false;
    }
    encoded.data[0] = faults->active_mask;
    encoded.data[1] = faults->pending_mask;
    *frame = encoded;
    return true;
}

bool bms_can_decode_faults(const BmsCanFrame *frame, BmsCanFaults *faults)
{
    if (faults == NULL || !has_header(frame, BMS_CAN_FAULTS_ID, FAULTS_DLC)) {
        return false;
    }
    faults->active_mask = frame->data[0];
    faults->pending_mask = frame->data[1];
    return true;
}
