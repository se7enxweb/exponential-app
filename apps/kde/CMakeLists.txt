# SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# The Exponential App for KDE Plasma: Qt 6, QML and Kirigami.

cmake_minimum_required(VERSION 3.24)

file(READ "${CMAKE_CURRENT_SOURCE_DIR}/VERSION" EXP_APP_VERSION)
string(STRIP "${EXP_APP_VERSION}" EXP_APP_VERSION)

project(exponential-app-kde VERSION ${EXP_APP_VERSION} LANGUAGES CXX)

set(QT_MIN_VERSION "6.6.0")
set(KF_MIN_VERSION "6.3.0")

find_package(ECM ${KF_MIN_VERSION} REQUIRED NO_MODULE)
list(APPEND CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

# Before the KDE compiler settings: the generated client is built with its own (plain Qt) flags.
find_package(Qt6 ${QT_MIN_VERSION} REQUIRED COMPONENTS Core Gui Network)
# The content REST client generated from the kernel contract (se7enxweb/exponentialcms-client-qt).
# Installed (Flatpak, Snap, distributions): find_package. Otherwise fetched at configure time.
find_package(ExponentialClient CONFIG QUIET)
if(NOT ExponentialClient_FOUND)
    include(FetchContent)
    FetchContent_Declare(exponentialcms_client_qt
        GIT_REPOSITORY https://github.com/se7enxweb/exponentialcms-client-qt.git
        GIT_TAG v0.0.2
        GIT_SHALLOW TRUE
        SOURCE_SUBDIR client
        EXCLUDE_FROM_ALL)
    FetchContent_MakeAvailable(exponentialcms_client_qt)
    set_target_properties(ExponentialClient PROPERTIES POSITION_INDEPENDENT_CODE ON)
    message(STATUS "exponentialcms-client-qt: fetched v0.0.2")
endif()

include(KDEInstallDirs)
include(KDECMakeSettings)
include(KDECompilerSettings NO_POLICY_SCOPE)
include(ECMSetupVersion)
include(ECMQmlModule)
include(ECMFindQmlModule)
include(FeatureSummary)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# White-label: the application id and the configuration file decide the brand (docs/spec.md, section 14).
set(EXP_APP_ID "earth.exponential.AppKde" CACHE STRING "Reverse-DNS application id (desktop file, D-Bus, Flatpak)")
set(EXP_APP_BINARY "exponential-app-kde" CACHE STRING "Name of the installed executable")
set(EXP_APP_CONFIG "${CMAKE_CURRENT_SOURCE_DIR}/../../config/app.config.json" CACHE FILEPATH
    "White-label configuration (config/app.config.json of the repository by default)")
set(EXP_GRAPHQL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../contract/graphql" CACHE PATH "Shared GraphQL documents")
set(EXP_TOKENS "${CMAKE_CURRENT_SOURCE_DIR}/../../design/tokens.json" CACHE FILEPATH "Design tokens")

# Name and URL scheme come from the configuration (desktop file, AppStream).
file(READ "${EXP_APP_CONFIG}" _exp_config)
string(JSON EXP_APP_NAME ERROR_VARIABLE _exp_err GET "${_exp_config}" app name)
if(_exp_err)
    set(EXP_APP_NAME "Exponential")
endif()
string(JSON EXP_URL_SCHEME ERROR_VARIABLE _exp_err GET "${_exp_config}" app urlScheme)
if(_exp_err)
    set(EXP_URL_SCHEME "earth.exponential.app")
endif()

ecm_setup_version(${PROJECT_VERSION} VARIABLE_PREFIX EXPAPP VERSION_HEADER "${CMAKE_CURRENT_BINARY_DIR}/expapp-version.h")

find_package(Qt6 ${QT_MIN_VERSION} REQUIRED COMPONENTS Core Gui Widgets Network Qml Quick QuickControls2 Sql Test)
find_package(KF6 ${KF_MIN_VERSION} REQUIRED COMPONENTS Kirigami I18n CoreAddons DBusAddons ColorScheme Config)
find_package(Qt6Keychain REQUIRED)

ecm_find_qmlmodule(org.kde.kirigamiaddons.formcard 1.0)


# The shared files of the repository, built into a target: the white-label configuration, the design tokens and the
# GraphQL documents every platform sends (contract/graphql).
file(GLOB EXP_GRAPHQL_FILES CONFIGURE_DEPENDS ${EXP_GRAPHQL_DIR}/*.graphql)
function(exp_add_shared_resources target)
    set(files)
    foreach(f ${EXP_GRAPHQL_FILES})
        get_filename_component(name ${f} NAME)
        set_source_files_properties(${f} PROPERTIES QT_RESOURCE_ALIAS graphql/${name})
        list(APPEND files ${f})
    endforeach()
    set_source_files_properties(${EXP_APP_CONFIG} PROPERTIES QT_RESOURCE_ALIAS config/app.config.json)
    set_source_files_properties(${EXP_TOKENS} PROPERTIES QT_RESOURCE_ALIAS design/tokens.json)
    set_source_files_properties(${CMAKE_BINARY_DIR}/build_info.json PROPERTIES QT_RESOURCE_ALIAS build/build_info.json)
    set_source_files_properties(${EXP_LICENSE} PROPERTIES QT_RESOURCE_ALIAS legal/LICENSE.txt)
    set_source_files_properties(${EXP_BRAND_DIR}/mark.svg PROPERTIES QT_RESOURCE_ALIAS brand/mark.svg)
    list(APPEND files ${EXP_APP_CONFIG} ${EXP_TOKENS} ${CMAKE_BINARY_DIR}/build_info.json ${EXP_LICENSE} ${EXP_BRAND_DIR}/mark.svg)
    qt_add_resources(${target} expshared PREFIX / FILES ${files})
endfunction()

# Build info of S2 About (spec section 4): version, release line, branch, commit, tag, dates, contributors, from git
# at configure time. A build from a source tarball without git says "Development build".
set(EXP_BRAND_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../design/brand" CACHE PATH "Brand masters (mark.svg, app-icon-512.png)")
set(EXP_LICENSE "${CMAKE_CURRENT_SOURCE_DIR}/../../LICENSE" CACHE FILEPATH "License text shown in the app")
find_package(Git QUIET)
function(exp_git out)
    set(${out} "" PARENT_SCOPE)
    if(GIT_FOUND)
        execute_process(COMMAND ${GIT_EXECUTABLE} ${ARGN} WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
                        OUTPUT_VARIABLE value OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET RESULT_VARIABLE rc)
        if(rc EQUAL 0)
            set(${out} "${value}" PARENT_SCOPE)
        endif()
    endif()
endfunction()
exp_git(EXP_GIT_COMMIT rev-parse --short=7 HEAD)
exp_git(EXP_GIT_BRANCH rev-parse --abbrev-ref HEAD)
exp_git(EXP_GIT_TAG describe --tags --exact-match HEAD)
exp_git(EXP_GIT_AUTHORS log --format=%an -- .)
if(DEFINED ENV{GITHUB_REF_NAME} AND "$ENV{GITHUB_REF_TYPE}" STREQUAL "branch")
    set(EXP_GIT_BRANCH "$ENV{GITHUB_REF_NAME}")
endif()
string(TIMESTAMP EXP_BUILD_DATE "%Y-%m-%dT%H:%M:%SZ" UTC)
string(TIMESTAMP EXP_BUILD_DAY "%Y-%m-%d" UTC)
set(EXP_RELEASED "${EXP_BUILD_DAY}")
if(EXP_GIT_TAG)
    exp_git(EXP_RELEASED log -1 --format=%cs ${EXP_GIT_TAG})
endif()
string(REPLACE "\n" ";" _authors "${EXP_GIT_AUTHORS}")
list(REMOVE_DUPLICATES _authors)
list(FILTER _authors EXCLUDE REGEX "\\[bot\\]")
list(SORT _authors)
set(EXP_CONTRIBUTORS_JSON "")
foreach(a ${_authors})
    string(REPLACE "\"" "" a "${a}")
    list(APPEND EXP_CONTRIBUTORS_JSON "\"${a}\"")
endforeach()
list(JOIN EXP_CONTRIBUTORS_JSON ", " EXP_CONTRIBUTORS_JSON)
string(REGEX MATCH "^[0-9]+\\.[0-9]+" EXP_LINE "${PROJECT_VERSION}")
foreach(v EXP_GIT_BRANCH EXP_GIT_COMMIT EXP_GIT_TAG)
    if(${v} AND NOT "${${v}}" STREQUAL "HEAD")
        set(${v}_JSON "\"${${v}}\"")
    else()
        set(${v}_JSON "null")
    endif()
endforeach()
configure_file(build_info.json.in ${CMAKE_CURRENT_BINARY_DIR}/build_info.json @ONLY)

add_subdirectory(src)

include(CTest)
if(BUILD_TESTING)
    add_subdirectory(tests)
endif()

ki18n_install(po)

feature_summary(WHAT ALL INCLUDE_QUIET_PACKAGES FATAL_ON_MISSING_REQUIRED_PACKAGES)
