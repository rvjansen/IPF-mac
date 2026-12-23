cmake_minimum_required(VERSION 3.22)
project(crxview_mobile C)
set(CREXX_MOBILE_DEMO OFF CACHE BOOL "")
set(CREXX_MOBILE_TESTS OFF CACHE BOOL "")
add_subdirectory("${CREXX_SOURCE_DIR}/ports/mobile" mobile)

# Compile the bridge with the same VM layout and feature flags as rxlean.
target_sources(rxlean_lib PRIVATE ../crexx/inf.c ../crexx/project.c)
target_compile_definitions(rxlean_lib PRIVATE INF_BYTECODE)
target_include_directories(rxlean_lib PRIVATE "${CREXX_SOURCE_DIR}/interpreter/jit")
foreach(module inf_reader markdown_reader inf_layout boo_reader boo_layout bitmap djvu_reader pdf_reader markdown inf2ipf)
    configure_file("../crexx/${module}.crexx" "${module}.crexx" COPYONLY)
    add_custom_command(OUTPUT "${module}.rxbin"
        COMMAND "${CREXX_HOST_BUILD_DIR}/bin/rxc" ${module}
        COMMAND "${CREXX_HOST_BUILD_DIR}/bin/rxas" ${module}
        DEPENDS "${CMAKE_CURRENT_BINARY_DIR}/${module}.crexx")
    list(APPEND packages "${CMAKE_CURRENT_BINARY_DIR}/${module}.rxbin")
endforeach()
list(APPEND packages "${CREXX_HOST_BUILD_DIR}/bin/library.rxbin" "${CREXX_HOST_BUILD_DIR}/bin/classlib.rxbin")
add_custom_command(OUTPUT packages.c
    COMMAND python3 "${CMAKE_CURRENT_SOURCE_DIR}/embed.py" ${packages}
    DEPENDS embed.py ${packages} VERBATIM)
target_sources(rxlean_lib PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/packages.c")
add_custom_target(bytecode DEPENDS packages.c)
add_dependencies(rxlean_lib bytecode)
