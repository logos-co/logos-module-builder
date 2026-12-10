cmake_minimum_required(VERSION 3.24)
project(sample_cfg_ui_backend LANGUAGES CXX)

find_package(LogosSdk REQUIRED)
find_package(LogosViewModule REQUIRED)

set(LOGOS_GENERATED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/generated" CACHE PATH "")
set(LOGOS_PLACEMENT "direct" CACHE STRING "")
option(LOGOS_SHARED_RUNTIME "" OFF)

add_library(sample_cfg_ui_backend SHARED
    "${LOGOS_GENERATED_DIR}/sample_cfg_ui_backend_module.cpp"
    src/sample_cfg_ui_impl.cpp
)

target_include_directories(sample_cfg_ui_backend PRIVATE "${LOGOS_GENERATED_DIR}")
target_link_libraries(sample_cfg_ui_backend PRIVATE LogosViewModule::view_cbor)
target_compile_options(sample_cfg_ui_backend PRIVATE -Wall -Wextra -Wpedantic -Werror)

logos_configure_module_target(
    TARGET sample_cfg_ui_backend
    EXPORTS_MAP "${LOGOS_GENERATED_DIR}/sample_cfg_ui_backend.map"
    EXPORTS_EXP "${LOGOS_GENERATED_DIR}/sample_cfg_ui_backend.exp"
    PLACEMENT "${LOGOS_PLACEMENT}"
)
