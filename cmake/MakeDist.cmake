if(NOT CONFIG STREQUAL "Release")
    message(FATAL_ERROR "The dist target requires the Release configuration.")
endif()

foreach(required IN ITEMS
        "${GAME_DIR}/main.lua"
        "${LOVE_EXE}"
        "${LOVE_DLL}"
        "${RUNTIME_DIR}/lua51.dll"
        "${RUNTIME_DIR}/SDL3.dll"
        "${RUNTIME_DIR}/OpenAL32.dll"
        "${MAZE_DLL}"
        "${MAZE_STATE_DLL}"
        "${MAZE_STATE_CORE_DLL}"
        "${PROJECT_DIR}/LICENSE"
        "${PROJECT_DIR}/extlibs/README-MazeBuilder.md"
        "${PROJECT_DIR}/cmake/ShiftHappens.cmd"
        "${LOVE_SOURCE_DIR}/license.txt")
    if(NOT EXISTS "${required}")
        message(FATAL_ERROR "Distribution input is missing: ${required}")
    endif()
endforeach()

file(MAKE_DIRECTORY "${OUTPUT_DIR}")

execute_process(
    COMMAND "${CMAKE_COMMAND}" -E tar cf "${OUTPUT_DIR}/ShiftHappens.love" --format=zip .
    WORKING_DIRECTORY "${GAME_DIR}"
    RESULT_VARIABLE archive_result
)
if(NOT archive_result EQUAL 0)
    message(FATAL_ERROR "Could not create the LÖVE game archive (exit ${archive_result}).")
endif()

file(COPY
    "${LOVE_EXE}"
    "${LOVE_DLL}"
    "${RUNTIME_DIR}/lua51.dll"
    "${RUNTIME_DIR}/SDL3.dll"
    "${RUNTIME_DIR}/OpenAL32.dll"
    "${MAZE_DLL}"
    "${MAZE_STATE_DLL}"
    "${MAZE_STATE_CORE_DLL}"
    ${MSVC_DLLS}
    "${PROJECT_DIR}/cmake/ShiftHappens.cmd"
    "${PROJECT_DIR}/LICENSE"
    "${PROJECT_DIR}/extlibs/README-MazeBuilder.md"
    DESTINATION "${OUTPUT_DIR}"
)
file(COPY_FILE "${LOVE_SOURCE_DIR}/license.txt" "${OUTPUT_DIR}/LOVE-LICENSE.txt")

message(STATUS "Windows distribution created at ${OUTPUT_DIR}")
