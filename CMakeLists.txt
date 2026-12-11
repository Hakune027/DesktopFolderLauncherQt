cmake_minimum_required(VERSION 3.21)

project(
    DesktopFolderLauncher
    VERSION 1.0.0
    LANGUAGES CXX
)
set(DESK_FOLDER_VERSION "${PROJECT_VERSION}" CACHE STRING "DeskFolder application version")
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)


find_package(Qt6 REQUIRED COMPONENTS
    Core
    Gui
    Qml
    Quick
    Widgets
    QuickControls2
)


qt_standard_project_setup()
qt_policy(SET QTP0001 NEW)
qt_policy(SET QTP0004 NEW)


qt_add_executable(
    DesktopFolderLauncher

    main.cpp


    src/AppItem.cpp
    src/AppItem.h


    src/FileManager.cpp
    src/FileManager.h


    src/IconProvider.cpp
    src/IconProvider.h


    src/DropHandler.cpp
    src/DropHandler.h

    src/FolderManager.cpp
    src/FolderManager.h

    src/FolderData.cpp
    src/FolderData.h

    src/WindowEffects.cpp
    src/WindowEffects.h

    src/AppController.cpp
    src/AppController.h

    src/DragController.cpp
    src/DragController.h
)

qt_add_qml_module(
    DesktopFolderLauncher

    URI DesktopFolderLauncher

    VERSION 1.0

    QML_FILES

        qml/Main.qml

        qml/FolderWindow.qml

        qml/FolderOverflowPanel.qml

        qml/FolderOverflowWindow.qml

        qml/FolderOverflowTransitionWindow.qml

        qml/AppIcon.qml

        qml/SettingsWindow.qml

        qml/FolderSpawner.qml

        qml/FolderSettingsWindow.qml

        qml/FluentIcon.qml

    RESOURCES
        assets/icons/app.svg
        assets/icons/folder.svg
        assets/icons/appearance.svg
        assets/icons/layout.svg
        assets/icons/behavior.svg
        assets/icons/info.svg
        assets/icons/add.svg
        assets/icons/settings.svg
        assets/icons/delete.svg
        assets/icons/lock.svg
        assets/icons/startup.svg
        assets/icons/close.svg
        assets/covers/arrows.svg
        assets/covers/multitask.svg
        assets/covers/projects.svg
        assets/covers/arrows-light.svg
        assets/covers/multitask-light.svg
        assets/covers/projects-light.svg

)

# QML cache generation, moc and rcc expose many independent jobs. Let CMake
# run those generators concurrently; the build command also uses --parallel.
include(ProcessorCount)
ProcessorCount(DESKTOP_FOLDER_BUILD_JOBS)
if(NOT DESKTOP_FOLDER_BUILD_JOBS OR DESKTOP_FOLDER_BUILD_JOBS EQUAL 0)
    set(DESKTOP_FOLDER_BUILD_JOBS 4)
endif()
set(CMAKE_AUTOGEN_PARALLEL ${DESKTOP_FOLDER_BUILD_JOBS})


target_link_libraries(
    DesktopFolderLauncher
    PRIVATE

    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::Widgets
    Qt6::QuickControls2
)
target_compile_definitions(DesktopFolderLauncher PRIVATE
    DESK_FOLDER_VERSION="${DESK_FOLDER_VERSION}"
    $<$<CONFIG:Release>:QT_NO_DEBUG_OUTPUT>
)
set_target_properties(DesktopFolderLauncher PROPERTIES WIN32_EXECUTABLE TRUE)
if(WIN32)
    target_sources(DesktopFolderLauncher PRIVATE resources/app.rc)
    target_link_libraries(DesktopFolderLauncher PRIVATE ole32 shell32 dwmapi gdi32)
endif()

install(TARGETS DesktopFolderLauncher
    RUNTIME DESTINATION bin
)

option(BUILD_TESTING "Build DeskFolder model tests" OFF)
if(BUILD_TESTING)
    enable_testing()
    find_package(Qt6 REQUIRED COMPONENTS Test)
    qt_add_executable(DesktopFolderLauncherTests
        tests/model_tests.cpp
        src/AppItem.cpp src/AppItem.h
        src/FileManager.cpp src/FileManager.h
        src/IconProvider.cpp src/IconProvider.h
        src/FolderData.cpp src/FolderData.h
        src/FolderManager.cpp src/FolderManager.h
    )
    set_target_properties(DesktopFolderLauncherTests PROPERTIES WIN32_EXECUTABLE FALSE)
    target_include_directories(DesktopFolderLauncherTests PRIVATE src)
    target_link_libraries(DesktopFolderLauncherTests PRIVATE
        Qt6::Core Qt6::Gui Qt6::Qml Qt6::Widgets Qt6::Test)
    if(WIN32)
        target_link_libraries(DesktopFolderLauncherTests PRIVATE ole32 shell32)
    endif()
    add_test(NAME model_tests COMMAND DesktopFolderLauncherTests)
    set_tests_properties(model_tests PROPERTIES
        ENVIRONMENT "QT_QPA_PLATFORM=offscreen"
        ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt6::Core>"
    )
endif()
