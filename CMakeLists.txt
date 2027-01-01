cmake_minimum_required(VERSION 3.22)

if(NOT DEFINED CMAKE_TOOLCHAIN_FILE)
    foreach(candidate "$ENV{VCPKG_ROOT}" "$ENV{VCPKG_INSTALLATION_ROOT}"
                      "$ENV{USERPROFILE}/vcpkg" "C:/vcpkg" "C:/dev/vcpkg" "C:/src/vcpkg")
        if(candidate AND EXISTS "${candidate}/scripts/buildsystems/vcpkg.cmake")
            set(CMAKE_TOOLCHAIN_FILE "${candidate}/scripts/buildsystems/vcpkg.cmake"
                CACHE FILEPATH "vcpkg toolchain" FORCE)
            break()
        endif()
    endforeach()
endif()
if(NOT DEFINED CMAKE_TOOLCHAIN_FILE)
    message(FATAL_ERROR
        "vcpkg not found. Set VCPKG_ROOT, or configure with\n"
        "  -DCMAKE_TOOLCHAIN_FILE=<vcpkg>/scripts/buildsystems/vcpkg.cmake")
endif()
set(VCPKG_TARGET_TRIPLET "x64-windows" CACHE STRING "")

project(app VERSION 1.0 LANGUAGES CXX)

set(APP_DISPLAY_NAME "AoWave" CACHE STRING "User-facing application name")
set(MAIN_MODULE_URI "App")

if(NOT WIN32 OR NOT MSVC)
    message(FATAL_ERROR "${APP_DISPLAY_NAME} builds with MSVC on Windows only (x64).")
endif()

set(CMAKE_AUTOMOC ON)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
string(TOUPPER "${CMAKE_BUILD_TYPE}" BUILD_TYPE_UPPER)

set(QT_NO_PRIVATE_MODULE_WARNING ON)
find_package(Qt6 REQUIRED COMPONENTS
    Quick QuickControls2 Qml Concurrent Sql Network Svg ShaderTools GuiPrivate QuickPrivate QuickTemplates2Private
    WebEngineCore WebEngineQuick WebEngineWidgets Widgets)
find_package(LibXml2 REQUIRED)
find_package(ZLIB REQUIRED)
find_package(unofficial-nayuki-qr-code-generator CONFIG REQUIRED)

qt_standard_project_setup()
qt_policy(SET QTP0004 NEW)
qt_policy(SET QTP0008 NEW)

file(GLOB_RECURSE SOURCES   CONFIGURE_DEPENDS RELATIVE ${PROJECT_SOURCE_DIR} src/*.cpp src/*.h)
file(GLOB_RECURSE QML_FILES CONFIGURE_DEPENDS RELATIVE ${PROJECT_SOURCE_DIR} src/ui/*.qml)
# loaded by address, so every theme may have a ButtonLook.qml; other files need their own names
file(GLOB_RECURSE LOOKS CONFIGURE_DEPENDS RELATIVE ${PROJECT_SOURCE_DIR} src/ui/Themes/*Look.qml)
set_source_files_properties(${LOOKS} PROPERTIES QT_QML_SKIP_QMLDIR_ENTRY TRUE)
file(GLOB_RECURSE THEME_SCRIPTS CONFIGURE_DEPENDS RELATIVE ${PROJECT_SOURCE_DIR} src/ui/Themes/*.js)
set_source_files_properties(${THEME_SCRIPTS} PROPERTIES QT_QML_SKIP_QMLDIR_ENTRY TRUE)
list(APPEND QML_FILES ${THEME_SCRIPTS})
file(GLOB_RECURSE RESOURCES CONFIGURE_DEPENDS RELATIVE ${PROJECT_SOURCE_DIR} resources/*)
# the typeface stands beside the program, where Windows maps it instead of keeping a copy
list(FILTER RESOURCES EXCLUDE REGEX "[.]ttc$")
list(APPEND RESOURCES src/library/store.sql)
file(GLOB SHADERS           CONFIGURE_DEPENDS RELATIVE ${PROJECT_SOURCE_DIR} src/ui/shaders/*.frag src/ui/shaders/*.vert)
list(FILTER SOURCES EXCLUDE REGEX "^src/app/(main|launcher)[.]cpp$")

find_package(Git QUIET)
if(GIT_FOUND AND EXISTS "${PROJECT_SOURCE_DIR}/.git")
    execute_process(COMMAND "${GIT_EXECUTABLE}" -c core.quotePath=false ls-files -- src
                    WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}" OUTPUT_VARIABLE tracked_files
                    RESULT_VARIABLE git_result OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
    if(git_result EQUAL 0 AND tracked_files)
        string(REPLACE "\n" ";" tracked_files "${tracked_files}")
        set(untracked_sources ${SOURCES})
        list(REMOVE_ITEM untracked_sources ${tracked_files})
        if(untracked_sources)
            list(JOIN untracked_sources "\n  " untracked_list)
            message(WARNING "Compiled but not tracked by git (git add, or delete):\n  ${untracked_list}")
        endif()
    endif()
endif()

file(GLOB LIBS CONFIGURE_DEPENDS ${PROJECT_SOURCE_DIR}/third-parties/lib/*)
if(NOT LIBS OR NOT EXISTS "${PROJECT_SOURCE_DIR}/third-parties/bin/libmpv-2.dll")
    message(FATAL_ERROR "libmpv and the tools are missing: run powershell -ExecutionPolicy Bypass -File scripts\\download-tools.ps1")
endif()
find_file(D3DCOMPILER_REDIST d3dcompiler_47.dll NO_DEFAULT_PATH
          PATHS "$ENV{WindowsSdkDir}Redist/D3D/x64" "C:/Program Files (x86)/Windows Kits/10/Redist/D3D/x64")
if(D3DCOMPILER_REDIST)
    file(COPY_FILE "${D3DCOMPILER_REDIST}" "${PROJECT_SOURCE_DIR}/third-parties/bin/d3dcompiler_47.dll" ONLY_IF_DIFFERENT)
endif()

configure_file(src/app/app.rc.in "${CMAKE_CURRENT_BINARY_DIR}/app.rc" @ONLY)

add_library(app_common INTERFACE)
target_compile_definitions(app_common INTERFACE
    APP_VERSION="${PROJECT_VERSION}"
    APP_NAME="${APP_DISPLAY_NAME}"
    MAIN_MODULE_URI="${MAIN_MODULE_URI}"
    NOMINMAX
    WIN32_LEAN_AND_MEAN)

target_compile_options(app_common INTERFACE
    /utf-8 /permissive- /Zc:__cplusplus /bigobj /W4 /external:W0
    /wd4702
    /we4458
)

# qmltyperegistrar includes headers by basename
list(TRANSFORM SOURCES REPLACE "/[^/]+$" "" OUTPUT_VARIABLE source_dirs)
list(REMOVE_DUPLICATES source_dirs)
list(TRANSFORM source_dirs PREPEND "${PROJECT_SOURCE_DIR}/")
target_include_directories(app_common INTERFACE
    ${PROJECT_SOURCE_DIR}/src ${PROJECT_SOURCE_DIR}/third-parties/includes ${source_dirs})
target_include_directories(app_common SYSTEM INTERFACE ${LIBXML2_INCLUDE_DIR})
if(CMAKE_EXPORT_COMPILE_COMMANDS)
    file(TO_CMAKE_PATH "$ENV{INCLUDE}" msvc_include_dirs)
    target_include_directories(app_common SYSTEM INTERFACE ${msvc_include_dirs})
endif()

target_link_libraries(app_common INTERFACE
    Qt6::Quick Qt6::QuickControls2 Qt6::Qml Qt6::Concurrent
    Qt6::Sql Qt6::Network Qt6::Svg Qt6::WebEngineCore Qt6::WebEngineQuick
    Qt6::Widgets Qt6::WebEngineWidgets
    Qt6::GuiPrivate Qt6::QuickPrivate Qt6::QuickTemplates2Private
    LibXml2::LibXml2 ZLIB::ZLIB unofficial::nayuki-qr-code-generator::nayuki-qr-code-generator
    ${LIBS}
    bcrypt crypt32 ncrypt dbghelp psapi ole32 uuid runtimeobject dwmapi
    d3d11 dxgi elscore xaudio2)

set_source_files_properties(src/ui/Ui.qml src/ui/Theme.qml src/ui/Secrets.qml src/ui/Components/CheatSheetData.qml src/ui/Components/CoverShelf.qml
    PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

set(qml_extra_args "")
if(BUILD_TYPE_UPPER STREQUAL "DEBUG")
    list(APPEND qml_extra_args NO_CACHEGEN)
endif()

qt_add_library(app_module STATIC)
target_link_libraries(app_module PUBLIC app_common)
qt_add_qml_module(app_module
    URI ${MAIN_MODULE_URI}
    OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/${MAIN_MODULE_URI}"
    VERSION 1.0
    RESOURCE_PREFIX "/"
    QML_FILES ${QML_FILES}
    SOURCES   ${SOURCES}
    DEPENDENCIES QtQuick
    ${qml_extra_args})

# as C++ text they took five times their size and the compiler's time
qt_add_resources(app_module "app_files" PREFIX "/${MAIN_MODULE_URI}" BIG_RESOURCES FILES ${RESOURCES})

# a Stage draws by itself, outside the scene graph's batches
set(STAGE_SHADERS ${SHADERS})
list(FILTER STAGE_SHADERS INCLUDE REGEX "/stage_")
list(FILTER SHADERS EXCLUDE REGEX "/stage_")
# precompiled to Direct3D bytecode, or the first painting of each kind waits for its shader
qt_add_shaders(app_module "app_shaders" PREFIX "/${MAIN_MODULE_URI}" BATCHABLE NOGLSL NOMSL PRECOMPILE FILES ${SHADERS})
qt_add_shaders(app_module "stage_shaders" PREFIX "/${MAIN_MODULE_URI}" NOGLSL NOMSL PRECOMPILE FILES ${STAGE_SHADERS})
target_precompile_headers(app_module PRIVATE src/pch.h)

qt_add_library(app_core SHARED src/app/main.cpp)
set_target_properties(app_core PROPERTIES OUTPUT_NAME "${APP_DISPLAY_NAME}Core")
target_link_libraries(app_core PRIVATE app_module app_moduleplugin)
# an incremental link is hardly faster and leaves 400 MB more
target_link_options(app_core PRIVATE $<$<CONFIG:Debug>:/INCREMENTAL:NO>)
if(BUILD_TYPE_UPPER STREQUAL "DEBUG")
    # the linker only ever adds to the one it finds
    add_custom_command(TARGET app_core PRE_LINK COMMAND ${CMAKE_COMMAND} -E rm -f "$<TARGET_PDB_FILE:app_core>")
endif()

add_executable(${PROJECT_NAME} WIN32 src/app/launcher.cpp "${CMAKE_CURRENT_BINARY_DIR}/app.rc" src/app/app.manifest)
set_target_properties(${PROJECT_NAME} PROPERTIES OUTPUT_NAME "${APP_DISPLAY_NAME}")
target_compile_definitions(${PROJECT_NAME} PRIVATE CORE_DLL=L"${APP_DISPLAY_NAME}Core.dll" APP_NAME=L"${APP_DISPLAY_NAME}"
    QT_BIN_DIR=L"$<TARGET_FILE_DIR:Qt6::Core>" SOURCE_DIR=L"${PROJECT_SOURCE_DIR}")
# static CRT, as app\bin is not on the path yet
set_property(TARGET ${PROJECT_NAME} PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
add_dependencies(${PROJECT_NAME} app_core)

if(EXISTS "${PROJECT_SOURCE_DIR}/dev/tests/CMakeLists.txt" AND BUILD_TYPE_UPPER STREQUAL "DEBUG")
    add_subdirectory(dev/tests tests)
endif()

set(shader_seed_default ON)
if(DEFINED ENV{CI} OR BUILD_TYPE_UPPER STREQUAL "DEBUG")
    set(shader_seed_default OFF)
endif()
option(AOWAVE_SHADER_SEED "Precompile the upscalers' shaders at build time" ${shader_seed_default})
if(AOWAVE_SHADER_SEED)
    add_custom_target(shader_seed ALL
        COMMAND ${CMAKE_COMMAND} -DAPP=$<TARGET_FILE:${PROJECT_NAME}> -DOUT=${CMAKE_BINARY_DIR}/shader-cache
                -DCONFIG=${PROJECT_SOURCE_DIR}/third-parties/mpv -P "${PROJECT_SOURCE_DIR}/scripts/seed-shaders.cmake"
        COMMENT "Preparing the upscalers' shaders (a few minutes when libmpv or the shaders changed)"
        USES_TERMINAL)
    add_dependencies(shader_seed ${PROJECT_NAME} app_core)
endif()

if(BUILD_TYPE_UPPER STREQUAL "RELEASE")
    set(CMAKE_INSTALL_PREFIX "${CMAKE_BINARY_DIR}/deploy" CACHE PATH "" FORCE)
    install(TARGETS ${PROJECT_NAME} RUNTIME DESTINATION .)
    install(TARGETS app_core RUNTIME DESTINATION app/bin)
    qt_generate_deploy_script(TARGET app_core OUTPUT_SCRIPT deploy_script CONTENT "
    set(QT_DEPLOY_PREFIX \"\${QT_DEPLOY_PREFIX}/app\")
    # only newer Qt files are copied, since a running copy keeps the current ones loaded
    qt_deploy_runtime_dependencies(
        EXECUTABLE \"$<TARGET_FILE:app_core>\"
        BIN_DIR bin
        NO_COMPILER_RUNTIME
        NO_OVERWRITE
        DEPLOY_TOOL_OPTIONS --qmldir \"${PROJECT_SOURCE_DIR}/src/ui\")
    ")
    install(SCRIPT ${deploy_script})
    get_filename_component(vc_dir "${CMAKE_CXX_COMPILER}/../../../../../../.." ABSOLUTE)
    file(GLOB crt_dirs "${vc_dir}/Redist/MSVC/*/x64/Microsoft.VC*.CRT")
    if(crt_dirs)
        list(SORT crt_dirs COMPARE NATURAL ORDER DESCENDING)
        list(GET crt_dirs 0 crt_dir)
        file(GLOB crt_dlls "${crt_dir}/*.dll")
        install(FILES ${crt_dlls} DESTINATION app/bin)
    else()
        message(WARNING "No Visual C++ redistributable beside ${CMAKE_CXX_COMPILER}; the package "
                        "will need the user to have it installed")
    endif()
    install(CODE [=[
        set(app "${CMAKE_INSTALL_PREFIX}/app")
        set(unshipped
            bin/opengl32sw.dll bin/Qt6ShaderTools.dll bin/Qt6QuickNativeStyle.dll
            qml/Qt5Compat qml/QtQuick/NativeStyle plugins/qmltooling plugins/position
            resources/qtwebengine_devtools_resources.pak
            bin/Qt6VirtualKeyboard.dll qml/QtQuick/VirtualKeyboard plugins/platforminputcontexts/qtvirtualkeyboardplugin.dll
            bin/Qt6Lottie.dll bin/Qt6LottieVectorImageGenerator.dll)
        foreach(style FluentWinUI3 Fusion Imagine Material Windows)
            list(APPEND unshipped qml/QtQuick/Controls/${style}
                 bin/Qt6QuickControls2${style}.dll bin/Qt6QuickControls2${style}StyleImpl.dll)
        endforeach()
        foreach(format qicns qtga qtiff qwbmp)
            list(APPEND unshipped plugins/imageformats/${format}.dll)
        endforeach()
        foreach(driver ibase mimer oci odbc psql)
            list(APPEND unshipped plugins/sqldrivers/qsql${driver}.dll)
        endforeach()
        foreach(path IN LISTS unshipped)
            file(REMOVE_RECURSE "${app}/${path}")
        endforeach()
        # the app loads its own JSON translations, never Qt's .qm
        file(GLOB unused "${app}/translations/qt*.qm" "${app}/translations/qtwebengine_locales/*.pak")
        list(FILTER unused EXCLUDE REGEX "/(en-US|zh-CN|zh-TW|ja|ko)[.]pak$")
        foreach(file IN LISTS unused)
            file(REMOVE "${file}")
        endforeach()
    ]=])
    install(CODE "set(source \"${PROJECT_SOURCE_DIR}\")")
    install(CODE [=[
        # Update in the Settings of a build folder's app changes the source tree's own
        file(STRINGS "${source}/scripts/download-tools.ps1" pinned REGEX "^ +\"[0-9A-F]+\".*yt-dlp[.]exe")
        string(REGEX MATCH "[0-9A-F]+" pinned "${pinned}")
        file(SHA256 "${source}/third-parties/bin/yt-dlp.exe" ours)
        string(TOUPPER "${ours}" ours)
        if(NOT ours STREQUAL pinned)
            message(FATAL_ERROR "third-parties/bin/yt-dlp.exe is not the pinned one: run scripts/download-tools.ps1")
        endif()
    ]=])
    file(GLOB runtime CONFIGURE_DEPENDS ${PROJECT_SOURCE_DIR}/third-parties/bin/* ${PROJECT_SOURCE_DIR}/resources/*.ttc)
    install(FILES ${runtime} DESTINATION app/bin)
    install(CODE "file(REMOVE_RECURSE \"\${CMAKE_INSTALL_PREFIX}/app/bin/mpv/shaders\")")
    install(DIRECTORY "${PROJECT_SOURCE_DIR}/third-parties/mpv/" DESTINATION app/bin/mpv)
    install(CODE "file(REMOVE_RECURSE \"\${CMAKE_INSTALL_PREFIX}/app/bin/shader-cache\")")
    install(DIRECTORY "${CMAKE_BINARY_DIR}/shader-cache/" DESTINATION app/bin/shader-cache OPTIONAL)

    set(vcpkg_bin "${VCPKG_INSTALLED_DIR}/${VCPKG_TARGET_TRIPLET}/bin")
    if(NOT EXISTS "${vcpkg_bin}")
        message(FATAL_ERROR "No vcpkg runtime DLLs at ${vcpkg_bin}. Deploying without them produces a "
                            "build that cannot start; set VCPKG_INSTALLED_DIR if they live elsewhere.")
    endif()
    install(DIRECTORY "${vcpkg_bin}/" DESTINATION app/bin
            FILES_MATCHING PATTERN "*.dll")
endif()

message(STATUS "** Build type : ${CMAKE_BUILD_TYPE}")
if(BUILD_TYPE_UPPER STREQUAL "RELEASE")
    message(STATUS "** Deploy dir : ${CMAKE_INSTALL_PREFIX}")
endif()
