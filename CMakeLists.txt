cmake_minimum_required(VERSION 3.16)
project(CellVeriq VERSION 0.1.0 LANGUAGES C)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

if(MSVC)
    add_compile_options(/W4 /utf-8)
elseif(CMAKE_C_COMPILER_ID MATCHES "GNU|Clang")
    add_compile_options(-Wall -Wextra -Wpedantic)
endif()

add_library(bms STATIC firmware/src/bms.c)
add_library(bms_can STATIC firmware/src/bms_can.c)
target_include_directories(bms PUBLIC firmware/include)
target_include_directories(bms_can PUBLIC firmware/include)
if(UNIX)
    target_link_libraries(bms PUBLIC m)
endif()

add_executable(bms_replay simulation/bms_replay.c)
target_link_libraries(bms_replay PRIVATE bms bms_can)
add_executable(bms_can_demo communication/can/can_demo.c)
target_link_libraries(bms_can_demo PRIVATE bms_can)

include(CTest)
set(CELLVERIQ_REPLAY_DATASET "" CACHE FILEPATH "Optional MATLAB scenario CSV to verify via firmware replay")
option(CELLVERIQ_CHECK_DBC "Run the Python DBC check and virtual CAN loopback" OFF)

if(BUILD_TESTING)
    add_executable(test_bms tests/test_bms.c)
    target_link_libraries(test_bms PRIVATE bms)
    add_test(NAME bms_unit COMMAND test_bms)

    add_executable(test_can tests/test_can.c)
    target_link_libraries(test_can PRIVATE bms_can)
    add_test(NAME can_unit COMMAND test_can)

    add_test(NAME replay_integration COMMAND bms_replay --verify
        "${CMAKE_CURRENT_SOURCE_DIR}/tests/fixtures/replay_cases.csv")
    add_test(NAME replay_rejects_bad_csv COMMAND bms_replay
        "${CMAKE_CURRENT_SOURCE_DIR}/tests/fixtures/replay_invalid.csv")
    set_tests_properties(replay_rejects_bad_csv PROPERTIES WILL_FAIL TRUE)

    if(CELLVERIQ_REPLAY_DATASET)
        add_test(NAME replay_exported_dataset COMMAND bms_replay --verify
            "${CELLVERIQ_REPLAY_DATASET}")
    endif()

    if(CELLVERIQ_CHECK_DBC)
        find_package(Python3 3.10 REQUIRED COMPONENTS Interpreter)
        add_test(NAME can_dbc_contract COMMAND "${Python3_EXECUTABLE}"
            "${CMAKE_CURRENT_SOURCE_DIR}/communication/can/check_dbc.py"
            "$<TARGET_FILE:bms_can_demo>")
        add_test(NAME can_virtual_loopback COMMAND "${Python3_EXECUTABLE}"
            "${CMAKE_CURRENT_SOURCE_DIR}/communication/can/demo_vcan.py"
            "$<TARGET_FILE:bms_can_demo>")
    endif()
endif()
