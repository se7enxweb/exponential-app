# SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
# SPDX-License-Identifier: GPL-2.0-or-later


# The logic without UI: tested on its own (tests/).
add_library(expcore STATIC
    core/apierror.cpp
    core/appconfig.cpp
    core/colorscheme.cpp
    core/contrast.cpp
    core/fieldcodec.cpp
    core/httpcache.cpp
    core/oauth.cpp
    core/pkce.cpp
    core/richtext.cpp
    core/routes.cpp
)
target_include_directories(expcore PUBLIC ${CMAKE_CURRENT_SOURCE_DIR} ${CMAKE_CURRENT_BINARY_DIR}/..)
target_link_libraries(expcore PUBLIC Qt6::Core Qt6::Gui Qt6::Sql)
set_target_properties(expcore PROPERTIES POSITION_INDEPENDENT_CODE ON)

# The services QML uses: network, sign-in, offline store, editor. Tested with a stand-in site.
add_library(expapp STATIC
    app/apiclient.cpp
    app/appcontext.cpp
    app/authmanager.cpp
    app/bookmarks.cpp
    app/capabilities.cpp
    app/contentlistmodel.cpp
    app/draftstore.cpp
    app/editsession.cpp
    app/imageprovider.cpp
    app/query.cpp
    app/repository.cpp
    app/richtextbridge.cpp
    app/secretstore.cpp
    app/services.cpp
    app/sitemanager.cpp
    app/uploadqueue.cpp
)
target_link_libraries(expapp PUBLIC
    expcore
    ExponentialClient
    Qt6::Network Qt6::Qml Qt6::Quick
    KF6::I18n KF6::CoreAddons KF6::ColorScheme KF6::ConfigCore
    qt6keychain
)
# The generated client's headers are plain Qt (implicit string casts, exceptions): only the file that includes them
# is compiled with those allowed.
set_source_files_properties(app/apiclient.cpp PROPERTIES COMPILE_OPTIONS
    "-UQT_NO_CAST_FROM_ASCII;-UQT_NO_CAST_FROM_BYTEARRAY;-UQT_NO_CAST_TO_ASCII;-UQT_NO_KEYWORDS;-fexceptions")
target_compile_definitions(expapp PUBLIC EXP_APP_ID="${EXP_APP_ID}" $<$<CONFIG:Debug>:EXP_DEBUG_BUILD>)

# Resources: QML, the white-label configuration, the design tokens and the shared GraphQL documents.
file(GLOB_RECURSE EXP_QML_FILES RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS qml/*.qml qml/*.js)
add_executable(${EXP_APP_BINARY} main.cpp)
qt_add_resources(${EXP_APP_BINARY} expqml PREFIX / FILES ${EXP_QML_FILES})
exp_add_shared_resources(${EXP_APP_BINARY})
target_link_libraries(${EXP_APP_BINARY} PRIVATE expapp Qt6::Widgets Qt6::QuickControls2 KF6::DBusAddons)
install(TARGETS ${EXP_APP_BINARY} ${KDE_INSTALL_TARGETS_DEFAULT_ARGS})

# The brand must be accessible: the build fails when brand.primary cannot reach 4.5:1 (spec 14).
add_executable(exp-brand-check ../tools/brandcheck.cpp)
target_link_libraries(exp-brand-check PRIVATE expcore)
add_custom_command(TARGET ${EXP_APP_BINARY} POST_BUILD
    COMMAND exp-brand-check ${EXP_APP_CONFIG} ${EXP_TOKENS}
    COMMENT "Checking the contrast of the brand colors")

# Desktop integration
configure_file(${CMAKE_CURRENT_SOURCE_DIR}/../data/app.desktop.in ${CMAKE_CURRENT_BINARY_DIR}/${EXP_APP_ID}.desktop @ONLY)
configure_file(${CMAKE_CURRENT_SOURCE_DIR}/../data/app.metainfo.xml.in ${CMAKE_CURRENT_BINARY_DIR}/${EXP_APP_ID}.metainfo.xml @ONLY)
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/${EXP_APP_ID}.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/${EXP_APP_ID}.metainfo.xml DESTINATION ${KDE_INSTALL_METAINFODIR})
install(FILES ${EXP_BRAND_DIR}/mark.svg DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/scalable/apps RENAME ${EXP_APP_ID}.svg)
install(FILES ${EXP_BRAND_DIR}/app-icon-512.png DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/512x512/apps RENAME ${EXP_APP_ID}.png)
install(FILES ../data/icons/app-symbolic.svg DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/symbolic/apps RENAME ${EXP_APP_ID}-symbolic.svg)
