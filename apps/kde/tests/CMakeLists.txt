# SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
# SPDX-License-Identifier: GPL-2.0-or-later

include(ECMAddTests)
find_package(Python3 REQUIRED COMPONENTS Interpreter)

ecm_add_tests(
    tst_core.cpp
    tst_fieldcodec.cpp
    tst_richtext.cpp
    tst_httpcache.cpp
    LINK_LIBRARIES expcore Qt6::Test
)
foreach(t tst_core tst_fieldcodec tst_richtext tst_httpcache)
    target_compile_definitions(${t} PRIVATE SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
endforeach()

# The services against a stand-in site (tests/mock_site.py): never a live server in CI (spec 19).
ecm_add_test(tst_services.cpp TEST_NAME tst_services LINK_LIBRARIES expapp Qt6::Test)
exp_add_shared_resources(tst_services)
target_compile_definitions(tst_services PRIVATE
    MOCK_SITE="${CMAKE_CURRENT_SOURCE_DIR}/mock_site.py"
    PYTHON="${Python3_EXECUTABLE}")

# The QML: every page loads without errors, in English and German, light and dark (offscreen).
add_executable(tst_qml tst_qml.cpp)
target_link_libraries(tst_qml PRIVATE expapp Qt6::Test Qt6::Widgets Qt6::QuickControls2 KF6::I18n)
# A private session bus: without one every portal and settings lookup waits for its D-Bus timeout.
find_program(DBUS_RUN_SESSION dbus-run-session)
if(DBUS_RUN_SESSION)
    add_test(NAME tst_qml COMMAND ${DBUS_RUN_SESSION} -- $<TARGET_FILE:tst_qml>)
else()
    add_test(NAME tst_qml COMMAND tst_qml)
endif()
exp_add_shared_resources(tst_qml)
target_compile_definitions(tst_qml PRIVATE
    QML_DIR="${CMAKE_CURRENT_SOURCE_DIR}/../src/qml"
    MOCK_SITE="${CMAKE_CURRENT_SOURCE_DIR}/mock_site.py"
    PYTHON="${Python3_EXECUTABLE}")
set_tests_properties(tst_services PROPERTIES TIMEOUT 300)
set_tests_properties(tst_qml PROPERTIES TIMEOUT 600 ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QT_QUICK_BACKEND=software;XDG_DATA_DIRS=${CMAKE_BINARY_DIR}/po:/usr/local/share:/usr/share")

# The desktop file and the AppStream metadata are valid.
find_program(DESKTOP_FILE_VALIDATE desktop-file-validate)
find_program(APPSTREAMCLI appstreamcli)
if(DESKTOP_FILE_VALIDATE)
    add_test(NAME desktop-file COMMAND ${DESKTOP_FILE_VALIDATE} ${CMAKE_BINARY_DIR}/src/${EXP_APP_ID}.desktop)
endif()
if(APPSTREAMCLI)
    add_test(NAME metainfo COMMAND ${APPSTREAMCLI} validate --no-net --explain ${CMAKE_BINARY_DIR}/src/${EXP_APP_ID}.metainfo.xml)
endif()
