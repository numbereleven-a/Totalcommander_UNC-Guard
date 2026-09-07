add_executable(path_normalizer_tests
    path_normalizer_tests.cpp
    ../src/path_normalizer.cpp
)

target_compile_features(path_normalizer_tests PRIVATE cxx_std_17)
target_compile_definitions(path_normalizer_tests PRIVATE UNICODE _UNICODE WIN32_LEAN_AND_MEAN NOMINMAX)

if(MSVC)
    target_compile_options(path_normalizer_tests PRIVATE /utf-8 /W4 /WX /permissive- /EHsc)
    set_property(TARGET path_normalizer_tests PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
else()
    target_compile_options(path_normalizer_tests PRIVATE -Wall -Wextra -Wpedantic)
endif()

add_test(NAME path_normalizer_tests COMMAND path_normalizer_tests)

find_program(WINDOWS_POWERSHELL powershell.exe REQUIRED)
add_test(NAME installer_tests COMMAND "${WINDOWS_POWERSHELL}" -NoProfile
    -ExecutionPolicy Bypass -File "${CMAKE_CURRENT_SOURCE_DIR}/installer_tests.ps1")
set_tests_properties(installer_tests PROPERTIES TIMEOUT 60)

add_executable(plugin_runtime_tests plugin_runtime_tests.cpp)
target_compile_features(plugin_runtime_tests PRIVATE cxx_std_17)
target_compile_definitions(plugin_runtime_tests PRIVATE UNICODE _UNICODE WIN32_LEAN_AND_MEAN NOMINMAX)
target_link_libraries(plugin_runtime_tests PRIVATE user32)
if(MSVC)
    target_compile_options(plugin_runtime_tests PRIVATE /utf-8 /W4 /WX /permissive- /EHsc)
endif()
add_test(NAME plugin_runtime_tests COMMAND plugin_runtime_tests $<TARGET_FILE:TCUNCGuard>)
set_tests_properties(plugin_runtime_tests PROPERTIES TIMEOUT 20)
