cmake_minimum_required(VERSION 3.24)

project(ShiftHappens VERSION 0.2.1 LANGUAGES C CXX)

if(NOT WIN32 OR NOT MSVC)
    message(FATAL_ERROR "This LÖVE toolchain requires Windows and the Microsoft C++ compiler.")
endif()

include(FetchContent)

# LÖVE 12.0 is still in development. Pin both repositories to compatible
# revisions instead of silently changing the toolchain on every configure.
FetchContent_Declare(
    love2d
    GIT_REPOSITORY https://github.com/love2d/love.git
    GIT_TAG def245102c67909f9902095af613b1ae05249b62
    SOURCE_SUBDIR no-cmake-project
)
FetchContent_Declare(
    love2d_megasource
    GIT_REPOSITORY https://github.com/love2d/megasource.git
    GIT_TAG 14937cda16712142223af85301d261153a35719b
)

FetchContent_MakeAvailable(love2d)
set(MEGA_LOVE "${love2d_SOURCE_DIR}")
# Keep FreeType from silently linking optional libraries installed outside
# Megasource; otherwise release binaries can depend on unrelated toolchains.
set(FT_DISABLE_BZIP2 ON CACHE BOOL "Disable external FreeType bzip2" FORCE)
set(FT_DISABLE_BROTLI ON CACHE BOOL "Disable external FreeType Brotli" FORCE)
set(FT_DISABLE_PNG ON CACHE BOOL "Disable external FreeType PNG" FORCE)
set(FT_DISABLE_HARFBUZZ ON CACHE BOOL "Disable external FreeType HarfBuzz" FORCE)
FetchContent_MakeAvailable(love2d_megasource)

if(NOT TARGET love)
    message(FATAL_ERROR "Megasource did not create the LÖVE executable target.")
endif()

# Megasource exposes zlib to FreeType without propagating its include path.
target_link_libraries(freetype PRIVATE zlibstatic)

get_directory_property(LOVE_RUNTIME_LIBS
    DIRECTORY "${love2d_megasource_SOURCE_DIR}"
    DEFINITION MEGA_MSVC_DLLS
)
if(NOT LOVE_RUNTIME_LIBS)
    message(FATAL_ERROR "Megasource did not find the MSVC runtime DLLs needed for distribution.")
endif()

add_custom_target(dist
    COMMAND "${CMAKE_COMMAND}"
        "-DCONFIG=$<CONFIG>"
        "-DGAME_DIR=${CMAKE_CURRENT_SOURCE_DIR}/shifthappens"
        "-DOUTPUT_DIR=${CMAKE_CURRENT_SOURCE_DIR}/dist/ShiftHappens-win64"
        "-DLOVE_EXE=$<TARGET_FILE:love>"
        "-DLOVE_DLL=$<TARGET_FILE:liblove>"
        "-DRUNTIME_DIR=$<TARGET_FILE_DIR:love>"
        "-DMAZE_DLL=${CMAKE_CURRENT_SOURCE_DIR}/extlibs/maze.dll"
        "-DMAZE_STATE_DLL=${CMAKE_CURRENT_SOURCE_DIR}/extlibs/mazebuilder_8.13.213.dll"
        "-DMAZE_STATE_CORE_DLL=${CMAKE_CURRENT_SOURCE_DIR}/extlibs/mazebuildercore_shared.dll"
        "-DPROJECT_DIR=${CMAKE_CURRENT_SOURCE_DIR}"
        "-DLOVE_SOURCE_DIR=${love2d_SOURCE_DIR}"
        "-DMSVC_DLLS=${LOVE_RUNTIME_LIBS}"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/MakeDist.cmake"
    DEPENDS love
    VERBATIM
)

