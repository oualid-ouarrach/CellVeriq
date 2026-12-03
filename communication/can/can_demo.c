#include "bms_can.h"

#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>

/* Emit one simulated measurement snapshot in can-utils ID#DATA notation. */
int main(void)
{
    const BmsCanCells cells = {{2750, 3840, 3890, 3930}};
    const BmsCanPack pack = {14410, -250, 554, true, 42};
    const BmsCanSoc soc = {5321, 2, false, false};
    const BmsCanFaults faults = {0x01, 0x10};
    BmsCanFrame frames[4];

    if (!bms_can_encode_cells(&cells, &frames[0]) ||
        !bms_can_encode_pack(&pack, &frames[1]) ||
        !bms_can_encode_soc(&soc, &frames[2]) ||
        !bms_can_encode_faults(&faults, &frames[3])) {
        fputs("Could not serialize CAN demo snapshot\n", stderr);
        return EXIT_FAILURE;
    }
    for (size_t i = 0; i < sizeof frames / sizeof frames[0]; ++i) {
        printf("%03X#", (unsigned)frames[i].id);
        for (size_t byte = 0; byte < frames[i].dlc; ++byte) {
            printf("%02X", (unsigned)frames[i].data[byte]);
        }
        putchar('\n');
    }
    return EXIT_SUCCESS;
}
