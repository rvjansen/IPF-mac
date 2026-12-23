cmake_minimum_required(VERSION 3.25)
project(crxview LANGUAGES NONE)
include(CTest)

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_BINARY_DIR)
    message(FATAL_ERROR "Use a separate build directory, e.g. cmake -S . -B build")
endif()

set(CREXX_BIN "$ENV{CREXX_BIN}" CACHE PATH "Directory containing the matching cREXX tools and runtime")
if(NOT CREXX_BIN)
    find_program(crexx_rxc NAMES rxc HINTS "${PROJECT_SOURCE_DIR}/build/$ENV{VSCMD_ARG_TGT_ARCH}/crexx-llvm/bin"
        "${PROJECT_SOURCE_DIR}/build/crexx-llvm/bin" "${PROJECT_SOURCE_DIR}/../crexx_release/bin" REQUIRED)
    get_filename_component(bin "${crexx_rxc}" DIRECTORY)
    set(CREXX_BIN "${bin}" CACHE PATH "Directory containing the matching cREXX tools and runtime" FORCE)
endif()
get_filename_component(crexx_home "${CREXX_BIN}" DIRECTORY)
set(crexx_env "${CMAKE_COMMAND}" -E env "CREXX_BIN=${CREXX_BIN}" "CREXX_HOME=${crexx_home}"
    --modify "PATH=path_list_prepend:${CREXX_BIN}" --)
message(STATUS "Using cREXX in ${CREXX_BIN}")

set(engine_default ON)
if(WIN32 AND NOT EXISTS "${CREXX_BIN}/librxstdlib_forge.a" AND NOT EXISTS "${CREXX_BIN}/rxstdlib_forge.lib")
    set(engine_default OFF)
endif()
option(CRXVIEW_ENGINE "Build the native C bridge and export tools with rxforge" ${engine_default})
if(WIN32)
    option(CRXVIEW_VIEWER "Build the Windows WinUI viewer" ${CRXVIEW_ENGINE})
endif()

set(tools "${PROJECT_BINARY_DIR}/bin")
file(MAKE_DIRECTORY "${tools}")
set(ipf_source "${PROJECT_SOURCE_DIR}/crexx/compiler/rxipfc.crexx")
if(WIN32)
    set(driver "${CREXX_BIN}/crexx.exe")
    set(ipfc "${tools}/rxipfc.exe")
    add_custom_command(OUTPUT "${ipfc}"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${ipf_source}" rxipfc.crexx
        COMMAND ${crexx_env} "${driver}" -native -noexec rxipfc.crexx
        DEPENDS "${ipf_source}" "${driver}" "${CREXX_BIN}/classlib.rxbin" "${CREXX_BIN}/library.rxbin"
        WORKING_DIRECTORY "${tools}" VERBATIM)
else()
    set(ipfc "${tools}/rxipfc")
    add_custom_command(OUTPUT "${ipfc}"
        COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${ipf_source}" rxipfc.crexx
        COMMAND ${crexx_env} "${CREXX_BIN}/rxc" rxipfc
        COMMAND ${crexx_env} "${CREXX_BIN}/rxas" rxipfc
        COMMAND ${crexx_env} "${CREXX_BIN}/rxforge" --no-stdlib -s -o rxipfc rxipfc.rxbin
                "${CREXX_BIN}/library.rxbin" "${CREXX_BIN}/classlib.rxbin"
        DEPENDS "${ipf_source}" "${CREXX_BIN}/classlib.rxbin" "${CREXX_BIN}/library.rxbin"
        WORKING_DIRECTORY "${tools}" VERBATIM)
endif()
add_custom_target(rxipfc ALL DEPENDS "${ipfc}")
if(BUILD_TESTING)
    add_test(NAME compile-guide COMMAND "${ipfc}" "${PROJECT_SOURCE_DIR}/README.ipf" "${PROJECT_BINARY_DIR}/README.inf")
endif()

if(CRXVIEW_ENGINE)
    include(cmake/Engine.cmake)
else()
    message(STATUS "Native engine disabled. Set CRXVIEW_ENGINE=ON with an LLVM-enabled cREXX build and zlib.")
endif()

if(CRXVIEW_VIEWER)
    if(NOT WIN32)
        message(FATAL_ERROR "CRXVIEW_VIEWER requires Windows. Use make viewer for the macOS app.")
    endif()
    if(NOT TARGET crxview_engine)
        message(FATAL_ERROR "The Windows viewer requires CRXVIEW_ENGINE=ON and an LLVM-enabled cREXX build.")
    endif()
    string(TOLOWER "${CMAKE_C_COMPILER_ARCHITECTURE_ID}" viewer_arch)
    if(NOT viewer_arch MATCHES "^(arm64|x64)$")
        message(FATAL_ERROR "Select an ARM64 or x64 MSVC target for the viewer.")
    endif()
    find_program(powershell NAMES pwsh powershell REQUIRED)
    set(viewer_command ${crexx_env} "${powershell}" -NoProfile -File "${PROJECT_SOURCE_DIR}/windows/build.ps1"
        -Arch "${viewer_arch}" -EnginePath "$<TARGET_FILE:crxview_engine>" -Configuration "$<IF:$<CONFIG:Debug>,Debug,Release>")
    set(viewer_dir "${PROJECT_BINARY_DIR}/viewer/$<IF:$<CONFIG:Debug>,Debug,Release>")
    add_custom_target(viewer ALL
        COMMAND ${viewer_command} -OutputDirectory "${viewer_dir}"
        DEPENDS crxview_engine rxipfc
        USES_TERMINAL VERBATIM)
    add_custom_target(run-viewer
        COMMAND "${viewer_dir}/CrxView.exe"
        DEPENDS viewer USES_TERMINAL VERBATIM)
    if(BUILD_TESTING)
        add_test(NAME viewer-readers COMMAND ${viewer_command} -TestOnly)
        add_custom_target(viewer-check COMMAND ${viewer_command} -TestOnly -DocumentTests -Python "${Python3_EXECUTABLE}"
            DEPENDS crxview_engine USES_TERMINAL VERBATIM)
    endif()
endif()
