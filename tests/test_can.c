#include "bms_can.h"

#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #condition); \
        exit(EXIT_FAILURE); \
    } \
} while (0)

static void check_frame(const BmsCanFrame *frame, uint16_t id, uint8_t dlc,
                        const uint8_t expected[8])
{
    CHECK(frame->id == id);
    CHECK(frame->dlc == dlc);
    CHECK(memcmp(frame->data, expected, sizeof frame->data) == 0);
}

static void test_cells(void)
{
    const BmsCanCells input = {{0, UINT16_MAX, 0x1234, 0x0f50}};
    const uint8_t expected[8] = {0x00, 0x00, 0xff, 0xff, 0x34, 0x12, 0x50, 0x0f};
    BmsCanCells result = {{0}};
    BmsCanFrame frame;

    CHECK(bms_can_encode_cells(&input, &frame));
    check_frame(&frame, 0x320, 8, expected);
    CHECK(bms_can_decode_cells(&frame, &result));
    CHECK(memcmp(input.cell_mv, result.cell_mv, sizeof input.cell_mv) == 0);

    frame.id = 0xa320;
    CHECK(!bms_can_decode_cells(&frame, &result));
    frame.id = 0x320;
    frame.dlc = 7;
    CHECK(!bms_can_decode_cells(&frame, &result));
    frame.dlc = 9;
    CHECK(!bms_can_decode_cells(&frame, &result));
    CHECK(!bms_can_decode_cells(NULL, &result));
    CHECK(!bms_can_decode_cells(&frame, NULL));
    CHECK(!bms_can_encode_cells(NULL, &frame));
    CHECK(!bms_can_encode_cells(&input, NULL));
}

static void test_pack(void)
{
    const BmsCanPack minimum = {0, INT16_MIN, INT16_MIN, false, 0};
    const BmsCanPack maximum = {UINT16_MAX, INT16_MAX, INT16_MAX, true, UINT8_MAX};
    const BmsCanPack charging = {14625, -250, -237, true, 42};
    const uint8_t minimum_bytes[8] = {0x00, 0x00, 0x00, 0x80, 0x00, 0x80, 0x00, 0x00};
    const uint8_t maximum_bytes[8] = {0xff, 0xff, 0xff, 0x7f, 0xff, 0x7f, 0x01, 0xff};
    const uint8_t charging_bytes[8] = {0x21, 0x39, 0x06, 0xff, 0x13, 0xff, 0x01, 0x2a};
    const BmsCanPack inputs[] = {minimum, maximum, charging};
    const uint8_t *expected[] = {minimum_bytes, maximum_bytes, charging_bytes};
    BmsCanPack result = {0};
    BmsCanFrame frame;

    for (size_t i = 0; i < sizeof inputs / sizeof inputs[0]; ++i) {
        CHECK(bms_can_encode_pack(&inputs[i], &frame));
        check_frame(&frame, 0x321, 8, expected[i]);
        CHECK(bms_can_decode_pack(&frame, &result));
        CHECK(result.pack_voltage_mv == inputs[i].pack_voltage_mv);
        CHECK(result.current_ca == inputs[i].current_ca);
        CHECK(result.temperature_dc == inputs[i].temperature_dc);
        CHECK(result.measurements_valid == inputs[i].measurements_valid);
        CHECK(result.sample_counter == inputs[i].sample_counter);
    }

    frame.data[6] = 0x80;
    CHECK(!bms_can_decode_pack(&frame, &result));
    CHECK(result.measurements_valid);
    frame.data[6] = 1;
    frame.dlc = 6;
    CHECK(!bms_can_decode_pack(&frame, &result));
    frame.dlc = 8;
    frame.id = 0x320;
    CHECK(!bms_can_decode_pack(&frame, &result));
    CHECK(!bms_can_decode_pack(NULL, &result));
    CHECK(!bms_can_decode_pack(&frame, NULL));
    CHECK(!bms_can_encode_pack(NULL, &frame));
    CHECK(!bms_can_encode_pack(&minimum, NULL));
}

static void test_soc(void)
{
    const BmsCanSoc empty = {0, 0, true, false};
    const BmsCanSoc middle = {5321, 1, false, true};
    const BmsCanSoc full = {10000, 2, false, false};
    const BmsCanSoc bad_soc = {10001, 2, false, false};
    const BmsCanSoc bad_state = {10000, 3, false, false};
    const uint8_t empty_bytes[8] = {0x00, 0x00, 0x00, 0x01};
    const uint8_t middle_bytes[8] = {0xc9, 0x14, 0x01, 0x02};
    const uint8_t full_bytes[8] = {0x10, 0x27, 0x02, 0x00};
    const BmsCanSoc inputs[] = {empty, middle, full};
    const uint8_t *expected[] = {empty_bytes, middle_bytes, full_bytes};
    BmsCanSoc result = {0};
    BmsCanFrame frame;

    for (size_t i = 0; i < sizeof inputs / sizeof inputs[0]; ++i) {
        CHECK(bms_can_encode_soc(&inputs[i], &frame));
        check_frame(&frame, 0x322, 4, expected[i]);
        CHECK(bms_can_decode_soc(&frame, &result));
        CHECK(result.soc_centi_percent == inputs[i].soc_centi_percent);
        CHECK(result.state == inputs[i].state);
        CHECK(result.charge_allowed == inputs[i].charge_allowed);
        CHECK(result.discharge_allowed == inputs[i].discharge_allowed);
    }

    CHECK(!bms_can_encode_soc(&bad_soc, &frame));
    CHECK(!bms_can_encode_soc(&bad_state, &frame));
    CHECK(!bms_can_encode_soc(NULL, &frame));
    CHECK(!bms_can_encode_soc(&full, NULL));
    check_frame(&frame, 0x322, 4, full_bytes);

    frame.data[0] = 0x11;
    CHECK(!bms_can_decode_soc(&frame, &result));
    CHECK(result.soc_centi_percent == full.soc_centi_percent);
    frame.data[0] = 0x10;
    frame.data[2] = 3;
    CHECK(!bms_can_decode_soc(&frame, &result));
    frame.data[2] = 2;
    frame.data[3] = 0x04;
    CHECK(!bms_can_decode_soc(&frame, &result));
    frame.data[3] = 0;
    frame.id = 0x321;
    CHECK(!bms_can_decode_soc(&frame, &result));
    frame.id = 0x322;
    frame.dlc = 8;
    CHECK(!bms_can_decode_soc(&frame, &result));
    CHECK(!bms_can_decode_soc(NULL, &result));
    CHECK(!bms_can_decode_soc(&frame, NULL));
}

static void test_faults(void)
{
    const BmsCanFaults input = {0x95, 0x6a};
    const uint8_t expected[8] = {0x95, 0x6a};
    BmsCanFaults result = {0};
    BmsCanFrame frame;

    CHECK(bms_can_encode_faults(&input, &frame));
    check_frame(&frame, 0x323, 2, expected);
    CHECK(bms_can_decode_faults(&frame, &result));
    CHECK(result.active_mask == input.active_mask);
    CHECK(result.pending_mask == input.pending_mask);

    frame.id = 0x322;
    CHECK(!bms_can_decode_faults(&frame, &result));
    frame.id = 0x323;
    frame.dlc = 1;
    CHECK(!bms_can_decode_faults(&frame, &result));
    CHECK(!bms_can_decode_faults(NULL, &result));
    CHECK(!bms_can_decode_faults(&frame, NULL));
    CHECK(!bms_can_encode_faults(NULL, &frame));
    CHECK(!bms_can_encode_faults(&input, NULL));
}

int main(void)
{
    test_cells();
    test_pack();
    test_soc();
    test_faults();
    puts("CAN codec tests passed");
    return EXIT_SUCCESS;
}
