find_package(Qt6 REQUIRED COMPONENTS QuickPrivate)

qml_module(caelestia-multimedia
    URI Caelestia.Multimedia
    SOURCES
        visualsource.cpp
        imagecache.cpp
        ktxencoder.cpp
        visualanalyser.cpp
        remotecache.cpp
        mediautils.cpp
    QML_FILES
        Visual.qml
    LIBRARIES
        Qt::Quick
        Qt::QuickPrivate
        Qt::Multimedia
        Qt::Concurrent
        Qt::Network
        caelestia-util
        caelestia::caelestia
        rgbcx
)

if(BUILD_TESTING)
    add_subdirectory(tests)
endif()
